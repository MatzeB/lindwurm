//! Selective metadata copies for transformations that remap LLVM value inputs.
use super::*;
use std::collections::VecDeque;

struct MetadataCopy {
    original: MetadataId,
    distinct: bool,
    data: MetadataNodeData,
    inputs: Vec<ValueId>,
}

impl Module {
    /// Return metadata roots with their typed LLVM value inputs remapped.
    /// Existing nodes, slots, wrappers and publication roots are never changed.
    /// Only nodes that reach a changed input are copied; unaffected nodes retain
    /// identity. Copies preserve cycles, sharing, distinctness and scalar fields,
    /// and are anonymous. Returned roots follow input order, including repeats.
    ///
    /// Maps apply once to original direct typed inputs, without descending into
    /// LLVM constants. Every entry is checked, including unused ones. Types must
    /// match; identical duplicates are allowed and conflicts error. All reachable
    /// metadata and input links must be complete and reciprocally linked.
    /// Ordinary nodes cannot contain function-local values; DIArgLists require
    /// one coherent local scope. A fully remapped DIArgList may move functions.
    ///
    /// Publication/consumer contracts apply when clients attach returned roots.
    /// This does not copy wrappers/debug records, infer debug inline scopes or
    /// duplicate alias identities that do not reach remapped values. Errors and
    /// no-ops preserve all state, including arenas, use order and hint flags.
    pub fn clone_metadata_with_values(
        &mut self,
        roots: &[MetadataId],
        mapping: &[(ValueId, ValueId)],
    ) -> Result<Vec<MetadataId>, IrError> {
        self.clone_metadata_with_overrides(roots, mapping, &[])
    }

    // Block copies supply fresh, already checked assignment IDs. Explicit node
    // replacements are complete substitutions; do not descend into old roots.
    pub(super) fn clone_metadata_with_overrides(
        &mut self,
        roots: &[MetadataId],
        mapping: &[(ValueId, ValueId)],
        overrides: &[(MetadataId, MetadataId)],
    ) -> Result<Vec<MetadataId>, IrError> {
        let mut replacements = HashMap::default();
        for &(old, new) in overrides {
            let old_data = self
                .metadata_node(old)?
                .data
                .as_ref()
                .ok_or(IrError::BrokenLink)?;
            let new_data = self
                .metadata_node(new)?
                .data
                .as_ref()
                .ok_or(IrError::BrokenLink)?;
            if old_data.class() != new_data.class() {
                return Err(IrError::InvalidMetadata);
            }
            if replacements
                .insert(old, new)
                .is_some_and(|previous| previous != new)
            {
                return Err(IrError::ConflictingMetadataAssignment);
            }
        }
        replacements.retain(|old, new| old != new);
        let mut mapped = HashMap::default();
        for &(old, new) in mapping {
            if self.value(old)?.ty != self.value(new)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if mapped
                .insert(old, new)
                .is_some_and(|previous| previous != new)
            {
                return Err(IrError::ConflictingValueMapping);
            }
        }
        let mut queue: VecDeque<_> = roots.iter().copied().collect();
        let mut visited = HashSet::default();
        let mut parents: HashMap<MetadataId, Vec<MetadataId>> = HashMap::default();
        let mut affected = HashSet::default();
        let mut plans = vec![];
        while let Some(original) = queue.pop_front() {
            if !visited.insert(original) {
                continue;
            }
            if replacements.contains_key(&original) {
                continue;
            }
            let node = self.metadata_node(original)?;
            let data = node.data.as_ref().ok_or(IrError::BrokenLink)?;
            data.validate_types(&self.types)?;
            data.validate_debug(node.distinct)?;
            self.check_metadata_inputs(original, data)?;
            self.check_metadata_class_users(original)?;
            let mut inputs = vec![];
            let mut original_inputs = vec![];
            for (index, field) in data.values().enumerate() {
                match field {
                    MetadataValue::Node(child) => {
                        parents.entry(*child).or_default().push(original);
                        if replacements.contains_key(child) {
                            affected.insert(original);
                        }
                        queue.push_back(*child);
                    }
                    MetadataValue::TypedValue { ty, operand } => {
                        let slot = self.operand(*operand)?;
                        let old = slot.value.ok_or(IrError::BrokenLink)?;
                        if slot.index != index
                            || self.value(old)?.ty != *ty
                            || self
                                .value(old)?
                                .uses()
                                .iter()
                                .filter(|&&id| id == *operand)
                                .count()
                                != 1
                        {
                            return Err(IrError::BrokenLink);
                        }
                        let new = mapped.get(&old).copied().unwrap_or(old);
                        let value = self.value(new)?;
                        if matches!(value.kind, ValueKind::InlineAsm(_))
                            || matches!(self.value(old)?.kind, ValueKind::InlineAsm(_))
                            || matches!(
                                self.types[value.ty],
                                Type::Void | Type::Metadata | Type::Function { .. }
                            )
                        {
                            return Err(IrError::InvalidMetadata);
                        }
                        if data.class() == MetadataClass::Node
                            && (self.value_function(old)?.is_some()
                                || self.value_function(new)?.is_some())
                        {
                            return Err(IrError::InvalidMetadata);
                        }
                        if old != new {
                            affected.insert(original);
                        }
                        original_inputs.push(old);
                        inputs.push(new);
                    }
                    _ => {}
                }
            }
            if data.class() == MetadataClass::ArgumentList {
                self.check_debug_argument_values(&original_inputs)?;
                self.check_debug_argument_values(&inputs)?;
            }
            plans.push(MetadataCopy {
                original,
                distinct: node.distinct,
                data: data.clone(),
                inputs,
            });
        }
        // Ancestor closure includes every member of an affected cycle. This
        // avoids recursive cloning and preserves shared paths across all roots.
        let mut pending: Vec<_> = affected.iter().copied().collect();
        while let Some(node) = pending.pop() {
            for &parent in parents.get(&node).into_iter().flatten() {
                if affected.insert(parent) {
                    pending.push(parent);
                }
            }
        }
        if affected.is_empty() {
            return Ok(roots
                .iter()
                .map(|root| replacements.get(root).copied().unwrap_or(*root))
                .collect());
        }
        let mut uses = HashMap::default();
        for plan in plans
            .iter()
            .filter(|plan| affected.contains(&plan.original))
        {
            for &value in &plan.inputs {
                uses.entry(value)
                    .or_insert_with(|| self.values[value.slot()].uses.clone());
            }
        }
        let counts = (self.metadata_nodes.len(), self.operands.len());
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = (|| {
            let mut clones = HashMap::default();
            for plan in plans
                .iter()
                .filter(|plan| affected.contains(&plan.original))
            {
                clones.insert(plan.original, self.reserve_inline_metadata(plan.distinct));
            }
            // Stage the entire final graph before scope/operand checks, so
            // cycles and forward references never depend on installation order.
            for plan in plans
                .iter_mut()
                .filter(|plan| affected.contains(&plan.original))
            {
                let new = clones[&plan.original];
                let mut inputs = plan.inputs.iter();
                for (index, field) in plan.data.values_mut().enumerate() {
                    match field {
                        MetadataValue::Node(child) => {
                            *child = replacements
                                .get(child)
                                .or_else(|| clones.get(child))
                                .copied()
                                .unwrap_or(*child);
                        }
                        MetadataValue::TypedValue { operand, .. } => {
                            let value = *inputs.next().unwrap();
                            let slot = self.add_metadata_value_operand(new, index)?;
                            self.operands[slot.slot()].as_mut().unwrap().value = Some(value);
                            self.values[value.slot()].uses.push(slot);
                            *operand = slot;
                        }
                        _ => {}
                    }
                }
                self.metadata_nodes[new.slot()].data = Some(plan.data.clone());
            }
            for plan in plans
                .iter()
                .filter(|plan| affected.contains(&plan.original))
            {
                let new = clones[&plan.original];
                let data = self.metadata_node(new)?.data.as_ref().unwrap();
                self.check_metadata_inputs(new, data)?;
                self.check_metadata_class_users(new)?;
                for field in data.values() {
                    if let MetadataValue::TypedValue { operand, .. } = field {
                        self.check_operand_assignment(
                            *operand,
                            self.operand(*operand)?.value.unwrap(),
                        )?;
                    }
                }
            }
            Ok(roots
                .iter()
                .map(|root| {
                    replacements
                        .get(root)
                        .or_else(|| clones.get(root))
                        .copied()
                        .unwrap_or(*root)
                })
                .collect())
        })();
        if result.is_err() {
            self.metadata_nodes.truncate(counts.0);
            self.operands.truncate(counts.1);
            for (value, original) in uses {
                self.values[value.slot()].uses = original;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        } else {
            self.discard_use_list_orders();
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scope_reachability_matches_a_path_oracle_including_previsited_nodes() {
        for encoding in 0..256usize {
            let mut code = encoding;
            let edges: Vec<_> = (0..4)
                .map(|_| {
                    let next = code % 4;
                    code /= 4;
                    next
                })
                .collect();
            let mut module = Module::new();
            let nodes: Vec<_> = (0..4)
                .map(|_| module.reserve_inline_metadata(false))
                .collect();
            for i in 0..4 {
                module
                    .set_metadata_data(
                        nodes[i],
                        false,
                        MetadataNodeData::Tuple {
                            operands: vec![MetadataValue::Node(nodes[edges[i]])],
                        },
                    )
                    .unwrap();
            }
            for start in 0..4 {
                for target in 0..4 {
                    for initial in 0..16usize {
                        let mut expected_seen = initial;
                        let mut cursor = start;
                        let expected = loop {
                            if cursor == target {
                                break true;
                            }
                            if expected_seen & (1 << cursor) != 0 {
                                break false;
                            }
                            expected_seen |= 1 << cursor;
                            cursor = edges[cursor];
                        };
                        let mut seen: HashSet<_> = (0..4)
                            .filter(|&i| initial & (1 << i) != 0)
                            .map(|i| nodes[i])
                            .collect();
                        assert_eq!(
                            module
                                .metadata_reaches(nodes[start], nodes[target], &mut seen)
                                .unwrap(),
                            expected
                        );
                        let expected_seen: HashSet<_> = (0..4)
                            .filter(|&i| expected_seen & (1 << i) != 0)
                            .map(|i| nodes[i])
                            .collect();
                        assert_eq!(seen, expected_seen);
                    }
                }
            }
        }
    }

    #[cfg(debug_assertions)]
    #[test]
    fn scope_reachability_keeps_depth_first_error_order_and_forward_leaf_behavior() {
        let mut module = Module::new();
        let cycle = module.reserve_inline_metadata(false);
        module
            .set_metadata_data(
                cycle,
                false,
                MetadataNodeData::Tuple {
                    operands: vec![MetadataValue::Node(cycle)],
                },
            )
            .unwrap();
        let forward = module.reserve_inline_metadata(false);
        let target = module
            .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
            .unwrap();
        let unreachable = module
            .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
            .unwrap();
        let root = module
            .add_inline_metadata(
                false,
                MetadataNodeData::Tuple {
                    operands: vec![
                        MetadataValue::Node(cycle),
                        MetadataValue::Node(forward),
                        MetadataValue::Node(target),
                    ],
                },
            )
            .unwrap();
        let mut foreign = Module::new();
        let bad = foreign.reserve_inline_metadata(false);
        let Some(MetadataNodeData::Tuple { operands }) =
            &mut module.metadata_nodes[root.slot()].data
        else {
            panic!()
        };
        operands.push(MetadataValue::Node(bad));
        let mut seen = HashSet::default();
        assert!(module.metadata_reaches(root, target, &mut seen).unwrap());
        assert_eq!(seen, HashSet::from_iter([root, cycle, forward]));
        let mut seen = HashSet::default();
        assert_eq!(
            module.metadata_reaches(root, unreachable, &mut seen),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(
            seen,
            HashSet::from_iter([root, cycle, forward, target, bad])
        );
    }

    #[cfg(debug_assertions)]
    #[test]
    fn late_scope_failure_restores_all_copy_allocations_uses_and_active_hints() {
        let mut module = crate::llvm_parse::parse_module("define void @f(i32 %x) {\n %sum = add i32 %x, %x\n ret void\n uselistorder i32 %x, {1, 0}\n}\ndefine void @g(i32 %y) { ret void }\n").unwrap();
        let functions: Vec<_> = module.functions().map(|(id, _)| id).collect();
        let source = module.function(functions[0]).unwrap().arguments()[0];
        let target = module.function(functions[1]).unwrap().arguments()[0];
        let list = module.add_debug_argument_list(&[source, source]).unwrap();
        let hint = module
            .reserve_use_list_order(Some(functions[0]), vec![1, 0])
            .unwrap();
        module
            .set_use_list_target(hint, UseListTarget::Value(source))
            .unwrap();
        assert!(module.use_list_order_is_active(hint).unwrap());
        let root = module
            .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
            .unwrap();
        let wrapper = module
            .add_metadata_as_value(None, MetadataAsValueData::Node(root))
            .unwrap();
        let mut foreign = Module::new();
        let bad = foreign.reserve_inline_metadata(false);
        module.metadata_values[wrapper.slot()]
            .as_mut()
            .unwrap()
            .data = MetadataAsValueData::Node(bad);
        // The unrelated corrupt publication is only visited by the final local
        // scope check, after the fresh list and its reciprocal uses are staged.
        let before = format!("{module:?}");
        assert_eq!(
            module.clone_metadata_with_values(&[list], &[(source, target)]),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
