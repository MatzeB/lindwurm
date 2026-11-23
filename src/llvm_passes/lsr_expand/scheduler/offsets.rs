//! Share enclosing counter terms across proven defined invariant offsets.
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
}
