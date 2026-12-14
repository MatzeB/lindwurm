//! Temporary assembly identities for shared and cyclic anonymous metadata.
use super::*;

#[derive(Default, PartialEq)]
pub(super) struct MetadataSlots {
    pub numbers: HashMap<MetadataId, u64>,
    pub definitions: Vec<MetadataId>,
    pub roots: Vec<MetadataId>,
}

impl MetadataSlots {
    pub fn new(module: &Module) -> Result<Self, IrError> {
        let mut result = Self::default();
        let mut used = HashSet::default();
        for (id, node) in module.metadata_nodes() {
            if let Some(number) = node.number {
                result.numbers.insert(id, number);
                used.insert(number);
            }
        }
        let mut roots = Vec::new();
        for item in module.items() {
            match *item {
                ModuleItem::Metadata(id) => roots.push(id),
                ModuleItem::NamedMetadata(index) => {
                    roots.extend(&module.named_metadata(index)?.operands)
                }
                _ => {}
            }
        }
        for (_, global) in module.globals() {
            roots.extend(global.metadata().iter().map(|attachment| attachment.node));
        }
        for (_, symbol) in module.indirect_symbols() {
            roots.extend(symbol.metadata().iter().map(|attachment| attachment.node));
        }
        for (_, function) in module.functions() {
            roots.extend(function.metadata().iter().map(|attachment| attachment.node));
            for &block in function.blocks() {
                for &instruction in module.block(block)?.instructions() {
                    roots.extend(
                        module
                            .instruction(instruction)?
                            .metadata()
                            .iter()
                            .map(|attachment| attachment.node),
                    );
                }
            }
        }
        result.roots = roots.clone();
        for (_, value) in module.values() {
            if let ValueKind::MetadataAsValue(id) = value.kind
                && let MetadataAsValueData::Node(node) = module.metadata_as_value(id)?.data()
            {
                roots.extend(std::iter::repeat_n(*node, value.use_count()));
            }
        }
        let mut references = HashMap::<MetadataId, usize>::default();
        for &root in &roots {
            *references.entry(root).or_default() += 1;
        }
        let mut reachable = HashSet::default();
        let mut parents = HashMap::<MetadataId, Vec<MetadataId>>::default();
        let mut local = HashSet::default();
        let mut pending = roots;
        while let Some(id) = pending.pop() {
            if !reachable.insert(id) {
                continue;
            }
            let Some(data) = &module.metadata_node(id)?.data else {
                continue;
            };
            for value in data.values() {
                match value {
                    MetadataValue::Node(child) => {
                        module.metadata_node(*child)?;
                        *references.entry(*child).or_default() += 1;
                        parents.entry(*child).or_default().push(id);
                        pending.push(*child);
                    }
                    MetadataValue::TypedValue { operand, .. } => {
                        let value = module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                        if module.value_function(value)?.is_some() {
                            local.insert(id);
                        }
                    }
                    _ => {}
                }
            }
        }
        // Propagate local-value dependencies through shared edges and cycles.
        let mut pending: Vec<_> = local.iter().copied().collect();
        while let Some(id) = pending.pop() {
            for &parent in parents.get(&id).into_iter().flatten() {
                if local.insert(parent) {
                    pending.push(parent);
                }
            }
        }
        // Repeatedly remove anonymous leaves. Remaining nodes are on a cycle
        // or lead into one and need references to break recursive inlining.
        // Numbered children are already references and terminate an inline path.
        let mut degree = HashMap::default();
        let mut leaves = Vec::new();
        for (id, node) in module.metadata_nodes() {
            if node.number.is_some() || !reachable.contains(&id) {
                continue;
            }
            let mut count = 0;
            if let Some(data) = &node.data {
                for value in data.values() {
                    if let MetadataValue::Node(child) = value
                        && module.metadata_node(*child)?.number.is_none()
                    {
                        count += 1;
                    }
                }
            }
            degree.insert(id, count);
            if count == 0 {
                leaves.push(id);
            }
        }
        while let Some(id) = leaves.pop() {
            for parent in parents.get(&id).into_iter().flatten() {
                if let Some(count) = degree.get_mut(parent) {
                    *count -= 1;
                    if *count == 0 {
                        leaves.push(*parent);
                    }
                }
            }
        }
        let mut next = 0_u64;
        for (id, node) in module.metadata_nodes() {
            if node.number.is_some() || !reachable.contains(&id) {
                continue;
            }
            let cyclic = degree[&id] != 0;
            // DIArgList is Metadata, not an MDNode: even constant-only shared
            // lists must stay inline instead of gaining an invalid !N definition.
            if node
                .data
                .as_ref()
                .is_some_and(|data| data.class() == crate::llvm_ir::MetadataClass::ArgumentList)
            {
                if cyclic {
                    return Err(IrError::InvalidMetadata);
                }
                continue;
            }
            // LLVM writes every expression where it is used, shared or not.
            if !cyclic
                && !node.distinct
                && matches!(
                    node.data,
                    Some(MetadataNodeData::Specialized {
                        kind: crate::llvm_ir::DebugNodeKind::Expression,
                        ..
                    })
                )
            {
                continue;
            }
            if cyclic && local.contains(&id) {
                return Err(IrError::CrossFunction);
            }
            if !cyclic && (references.get(&id).copied().unwrap_or(0) < 2 || local.contains(&id)) {
                continue;
            }
            while used.contains(&next) {
                next = next.checked_add(1).ok_or(IrError::InvalidMetadata)?;
            }
            result.numbers.insert(id, next);
            result.definitions.push(id);
            used.insert(next);
        }
        Ok(result)
    }
}
