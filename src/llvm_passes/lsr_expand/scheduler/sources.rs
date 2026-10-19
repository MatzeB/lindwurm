//! Source eligibility at the actual read placement and recurrence phase.
//!
//! Capture-time proofs live in `reuse` (plain counters) and `tested` (consumed
//! values). These queries add the request-dependent checks. They never emit
//! instructions or cache an alias independently of its placement/options.
use super::*;

/// Exact reads can rebuild an unavailable next value. Offset candidates must
/// already be available; otherwise the next source is considered.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum SourceRead {
    Exact,
    Offset,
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
        let Some(&counter) = self.existing.get(&key.node) else {
            return Ok(None);
        };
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
        if matches!(self.nodes.node(key.node).kind, Kind::Counter { header, .. } if post.contains(&header))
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
