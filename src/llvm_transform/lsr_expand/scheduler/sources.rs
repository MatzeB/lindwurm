//! Source eligibility at the actual read placement and recurrence phase.
//!
//! Capture-time proofs live in `reuse` (plain counters) and `tested` (consumed
//! values). These queries add the request-dependent checks. They never emit
//! instructions or cache an alias independently of its placement/options.
use super::*;

/// Exact reads can rebuild an unavailable next value.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum SourceRead {
    Exact,
}

pub(super) enum SourceReuse {
    Available(ValueId),
    ReconstructPost {
        counter: ExistingCounter,
        header: BlockId,
        step: NodeId,
    },
}

impl ExpressionExpander<'_, '_, '_> {
    /// A plain source may supply its current or next value. Reconstructing an
    /// unavailable update is reserved for exact reads: offset reuse only uses
    /// an available value, preserving its existing source preference.
    pub(super) fn existing_source(
        &self,
        key: Key,
        preserves_start: bool,
        read: SourceRead,
    ) -> Result<Option<SourceReuse>, ExpansionError> {
        let source = self.existing_source_unrecorded(key, preserves_start, read)?;
        if source.is_some()
            && let Some((counter, flagged)) = self.reusable_counter(key.node)?
        {
            self.clear_flags_soon(flagged);
            self.reused.borrow_mut().push(counter);
            let updates = self.update_instructions(counter)?;
            self.emitter.plain_soon.borrow_mut().extend(updates);
        }
        Ok(source)
    }
    /// Let the expansions from here on reuse counters whose updates carry wrap flags: the caller
    /// clears those with [`Self::drop_reused_wrap_flags`] once they all succeeded.
    pub(crate) fn reuse_flagged_counters(&mut self) {
        self.flagged_reuse = true;
    }
    /// Python reuses a header counter whose update merely carries `nsw` or
    /// `nuw` and clears the flags: the reused counter wraps like the
    /// recurrence it computes. Do that once the whole expansion succeeded.
    pub(crate) fn drop_reused_wrap_flags(
        &mut self,
    ) -> Result<Vec<(ValueId, ValueId)>, ExpansionError> {
        let reused = std::mem::take(&mut *self.reused.borrow_mut());
        // The flags a reuse must clear so that the phi adds no poison (Python's
        // `_reusable_phi`, `poison_only_without_flags`).
        for id in std::mem::take(&mut *self.flagged.borrow_mut()) {
            if self.emitter.module.instruction(id).is_ok() {
                self.emitter.module.drop_poison_generating_flags(id)?;
            }
        }
        let mut joins: Vec<(ValueId, ValueId)> = Vec::new();
        for counter in reused {
            // A join of branch updates clears the flags along every one.
            let mut starts = vec![counter.increment];
            if let ValueKind::Instruction(id) = self.emitter.module.value(counter.increment)?.kind
                && self.emitter.module.instruction(id)?.opcode == Opcode::Phi
            {
                starts.clear();
                if !joins.iter().any(|&(_, join)| join == counter.increment) {
                    joins.push((counter.phi, counter.increment));
                }
                for edge in self
                    .emitter
                    .module
                    .instruction(id)?
                    .phi_incomings()
                    .ok_or(IrError::InvalidPhi)?
                {
                    starts.push(
                        self.emitter
                            .module
                            .operand(edge.value)?
                            .value
                            .ok_or(IrError::BrokenLink)?,
                    );
                }
            }
            for start in starts {
                let mut current = start;
                while current != counter.phi {
                    let ValueKind::Instruction(id) = self.emitter.module.value(current)?.kind
                    else {
                        break;
                    };
                    self.emitter.module.drop_poison_generating_flags(id)?;
                    let slot = self.emitter.module.instruction(id)?.operands()[0];
                    current = self
                        .emitter
                        .module
                        .operand(slot)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                }
            }
        }
        Ok(joins)
    }
    /// The instructions between the counter's phi and its value on the back edge (through a
    /// join of branch updates, along every one): those `drop_reused_wrap_flags` clears.
    pub(super) fn update_instructions(
        &self,
        counter: ExistingCounter,
    ) -> Result<Vec<InstructionId>, ExpansionError> {
        let module = &*self.emitter.module;
        let mut starts = vec![counter.increment];
        if let ValueKind::Instruction(id) = module.value(counter.increment)?.kind
            && module.instruction(id)?.opcode == Opcode::Phi
        {
            starts.clear();
            for edge in module
                .instruction(id)?
                .phi_incomings()
                .ok_or(IrError::InvalidPhi)?
            {
                starts.push(
                    module
                        .operand(edge.value)?
                        .value
                        .ok_or(IrError::BrokenLink)?,
                );
            }
        }
        let mut updates = Vec::new();
        for start in starts {
            let mut current = start;
            while current != counter.phi {
                let ValueKind::Instruction(id) = module.value(current)?.kind else {
                    break;
                };
                updates.push(id);
                current = module
                    .operand(module.instruction(id)?.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
            }
        }
        Ok(updates)
    }
    fn update_has_wrap_flags(&self, counter: ExistingCounter) -> Result<bool, ExpansionError> {
        let module = &*self.emitter.module;
        let mut starts = vec![counter.increment];
        if let ValueKind::Instruction(id) = module.value(counter.increment)?.kind
            && module.instruction(id)?.opcode == Opcode::Phi
        {
            starts.clear();
            for edge in module
                .instruction(id)?
                .phi_incomings()
                .ok_or(IrError::InvalidPhi)?
            {
                starts.push(
                    module
                        .operand(edge.value)?
                        .value
                        .ok_or(IrError::BrokenLink)?,
                );
            }
        }
        for start in starts {
            let mut current = start;
            while current != counter.phi {
                let ValueKind::Instruction(id) = module.value(current)?.kind else {
                    break;
                };
                let update = module.instruction(id)?;
                if update.has_poison_generating_flags() {
                    return Ok(true);
                }
                current = module
                    .operand(update.operands()[0])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
            }
        }
        Ok(false)
    }
    fn existing_source_unrecorded(
        &self,
        key: Key,
        preserves_start: bool,
        read: SourceRead,
    ) -> Result<Option<SourceReuse>, ExpansionError> {
        let Some((counter, _)) = self.reusable_counter(key.node)? else {
            return Ok(None);
        };
        if !self.flagged_reuse && self.update_has_wrap_flags(counter)? {
            return Ok(None);
        }
        let post = &self.options[key.options].post_increment;
        if !preserves_start || self.nodes.children_read_post_increment(key.node, post) {
            return Ok(None);
        }
        let Kind::Counter { header, step, .. } = self.nodes.node(key.node).kind else {
            unreachable!()
        };
        if !post.contains(&header) {
            if read == SourceRead::Exact {
                // Exact reads previously required availability rather than
                // silently falling back to a newly emitted counter.
                self.emitter.available(counter.phi, key.before)?;
                return Ok(Some(SourceReuse::Available(counter.phi)));
            }
            return Ok(self
                .emitter
                .placement
                .available(self.emitter.module, counter.phi, key.before)?
                .then_some(SourceReuse::Available(counter.phi)));
        }
        if self
            .emitter
            .placement
            .available(self.emitter.module, counter.increment, key.before)?
        {
            return Ok(Some(SourceReuse::Available(counter.increment)));
        }
        Ok(
            (read == SourceRead::Exact).then_some(SourceReuse::ReconstructPost {
                counter,
                header,
                step,
            }),
        )
    }
    pub(super) fn tested_counter_available(
        &self,
        node: NodeId,
        before: InstructionId,
        options: usize,
    ) -> Result<bool, ExpansionError> {
        if self
            .tested_value(Key {
                node,
                before,
                options,
            })?
            .is_some()
        {
            return Ok(true);
        }
        if let Some(family) = self.nodes.counter_family(node) {
            for &source in self.offset_sources.get(&family).into_iter().flatten() {
                if self
                    .tested_value(Key {
                        node: source,
                        before,
                        options,
                    })?
                    .is_some()
                {
                    return Ok(true);
                }
            }
        }
        Ok(false)
    }
    pub(super) fn tested_value(&self, key: Key) -> Result<Option<ValueId>, ExpansionError> {
        let post = &self.options[key.options].post_increment;
        // Python only remembers nodes without a recurrence, an enclosing
        // loop's included.
        if self.nodes.contains_counter(key.node)
            || matches!(self.nodes.node(key.node).kind, Kind::Counter { header, .. } if post.contains(&header))
            || self.nodes.children_read_post_increment(key.node, post)
        {
            return Ok(None);
        }
        let block = self.emitter.module.instruction(key.before)?.parent;
        for &super::super::tested::GuardedSource { value, guard } in
            self.tested.get(&key.node).into_iter().flatten()
        {
            if self.emitter.placement.strictly_dominates(guard, block)
                && self
                    .emitter
                    .placement
                    .available(self.emitter.module, value, key.before)?
            {
                return Ok(Some(value));
            }
        }
        Ok(None)
    }
}
