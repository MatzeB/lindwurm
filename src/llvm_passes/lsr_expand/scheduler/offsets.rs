//! Share enclosing counter terms across proven defined invariant offsets.
use super::*;
use num_traits::ToPrimitive;

impl ExpressionExpander<'_, '_, '_> {
    fn defined_offset(&self, root: NodeId) -> Result<bool, ExpansionError> {
        let mut pending = vec![root];
        let mut seen = HashSet::new();
        while let Some(id) = pending.pop() {
            if !seen.insert(id) {
                continue;
            }
            let node = self.nodes.node(id);
            let defined = match &node.kind {
                Kind::Unknown(value) => {
                    super::super::chain_definedness::guaranteed(self.emitter.module, *value)?
                }
                Kind::Binary(Opcode::UDiv, _, divisor) => {
                    matches!(&self.nodes.node(*divisor).kind, Kind::Constant(n) if n != &BigInt::from(0))
                }
                Kind::Binary(Opcode::Shl | Opcode::LShr, _, amount) => {
                    let bits = self.emitter.bits(&node.ty)?;
                    match &self.nodes.node(*amount).kind {
                        Kind::Constant(n) => n.to_u32().is_some_and(|shift| shift < bits),
                        _ => false,
                    }
                }
                _ => true,
            };
            if !defined {
                return Ok(false);
            }
            pending.extend(node.kind.children());
        }
        Ok(true)
    }
    fn offset_delta(
        &mut self,
        target: NodeId,
        source: NodeId,
        header: BlockId,
    ) -> Result<Option<NodeId>, ExpansionError> {
        if let Some(&delta) = self.offset_deltas.get(&(target, source)) {
            return Ok(delta);
        }
        let (_, target_form) = self.nodes.counter_form(target).ok_or(IrError::BrokenLink)?;
        let (_, source_form) = self.nodes.counter_form(source).ok_or(IrError::BrokenLink)?;
        let bits = target_form.start.bits();
        let data = match std::mem::replace(&mut self.data, Cow::Borrowed(self.source_data)) {
            Cow::Borrowed(data) => data.clone(),
            Cow::Owned(data) => data,
        };
        let mut algebra =
            RecurrenceExpressions::for_expansion(self.emitter.module, self.emitter.layout, data);
        let delta = algebra
            .add(&target_form.start, &source_form.start, -1)
            .and_then(|start| {
                Ok(Expression {
                    ty: Type::Integer(bits),
                    start,
                    step: algebra.constant(bits, 0)?,
                    base: None,
                })
            });
        self.data = Cow::Owned(algebra.into_data());
        let root = self
            .nodes
            .project(&delta?, header, &self.data, &self.emitter)?;
        // An offset read each iteration must not introduce poison or new undef
        // choices that the original initial-PHI read selected only once.
        let delta = self.defined_offset(root)?.then_some(root);
        self.offset_deltas.insert((target, source), delta);
        Ok(delta)
    }
    pub(super) fn index_offset_counter(&mut self, node: NodeId) {
        if let Some(family) = self.nodes.counter_family(node) {
            let sources = self.offset_sources.entry(family).or_default();
            if !sources.contains(&node) {
                sources.push(node);
            }
        }
    }
    pub(super) fn index_offset_sources(&mut self) {
        self.offset_sources.clear();
        // Hash iteration must not choose which source counter survives.
        let mut nodes: Vec<_> = self
            .existing
            .keys()
            .chain(self.tested.keys())
            .copied()
            .collect();
        nodes.sort_unstable();
        nodes.dedup();
        for node in nodes {
            self.index_offset_counter(node);
        }
    }
    pub(super) fn enclosing_offset_counter(
        &mut self,
        key: Key,
        header: BlockId,
        options: usize,
    ) -> Result<Option<(ValueId, NodeId)>, ExpansionError> {
        let Some(family) = self.nodes.counter_family(key.node) else {
            return Ok(None);
        };
        let post = self.options[key.options].post_increment.contains(&header);
        let candidates = self
            .offset_sources
            .get(&family)
            .cloned()
            .unwrap_or_default();
        for source in candidates {
            if source == key.node {
                continue;
            }
            let Some(delta) = self.offset_delta(key.node, source, header)? else {
                continue;
            };
            let mut value = None;
            if !self
                .nodes
                .children_read_post_increment(source, &self.options[key.options].post_increment)
                && let Some(counter) = self.existing.get(&source)
            {
                let candidate = if post { counter.increment } else { counter.phi };
                if self
                    .emitter
                    .placement
                    .available(self.emitter.module, candidate, key.before)?
                {
                    value = Some(candidate);
                }
            }
            if value.is_none() {
                value = self.tested_value(Key {
                    node: source,
                    ..key
                })?;
            }
            if value.is_none()
                && let Some(counter) = self.emitted_counters.get(&(source, options))
            {
                value = Some(self.emitter.counter_value(counter, key.before, post)?);
            }
            let Some(value) = value else { continue };
            return Ok(Some((value, delta)));
        }
        Ok(None)
    }
}
