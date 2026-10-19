//! Share enclosing counter terms that differ only by an initial constant.
use super::*;

impl ExpressionExpander<'_, '_, '_> {
    pub(super) fn index_offset_counter(&mut self, node: NodeId) {
        if let Some(family) = self.nodes.counter_family(node) {
            let sources = self.offset_sources.entry(family).or_default();
            if !sources.contains(&node) {
                sources.push(node);
            }
        }
    }
    pub(super) fn index_existing_offsets(&mut self) {
        self.offset_sources.clear();
        // Hash iteration must not choose which source counter survives.
        let mut nodes: Vec<_> = self.existing.keys().copied().collect();
        nodes.sort_unstable();
        for node in nodes {
            self.index_offset_counter(node);
        }
    }
    pub(super) fn enclosing_offset_counter(
        &mut self,
        key: Key,
        header: BlockId,
        options: usize,
    ) -> Result<Option<ValueId>, ExpansionError> {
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
            if value.is_none()
                && let Some(counter) = self.emitted_counters.get(&(source, options))
            {
                value = Some(self.emitter.counter_value(counter, key.before, post)?);
            }
            let Some(value) = value else { continue };
            let (_, target) = self
                .nodes
                .counter_form(key.node)
                .ok_or(IrError::BrokenLink)?;
            let (_, original) = self.nodes.counter_form(source).ok_or(IrError::BrokenLink)?;
            let offset =
                target.start.constant().to_bigint() - original.start.constant().to_bigint();
            let offset = self.emitter.integer_constant(target.start.bits(), offset)?;
            let replacement = if self.emitter.pointer(&target.ty)?.is_some() {
                self.emitter.byte_gep(value, offset, key.before)?
            } else {
                self.emitter
                    .binary(Opcode::Add, value, offset, key.before)?
            };
            return Ok(Some(replacement));
        }
        Ok(None)
    }
}
