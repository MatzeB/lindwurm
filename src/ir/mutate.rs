//! Control-flow mutations shared by passes.

use super::{BlockId, Context, EdgeId, RegionId};

impl<T, B, O> Context<T, B, O> {
    /// Preserves the outgoing slot and original destination edge/operands. Caller adds a terminator.
    pub fn split_edge(
        &mut self,
        e: EdgeId,
        label: impl Into<crate::bytes::ByteString>,
        properties: B,
    ) -> BlockId {
        let source = self.edge(e).source;
        let region = self.block(source).parent;
        let b = self.split_edge_unplaced(e, label, properties);
        self.regions[region.index()].blocks.pop();
        let pos = self
            .region(region)
            .blocks
            .iter()
            .position(|&id| id == source)
            .unwrap();
        self.regions[region.index()].blocks.insert(pos + 1, b);
        b
    }

    /// [`Self::split_edge`], with the new block left last in its region: many splits are put in
    /// place at once by [`Self::place_split_blocks`].
    pub fn split_edge_unplaced(
        &mut self,
        e: EdgeId,
        label: impl Into<crate::bytes::ByteString>,
        properties: B,
    ) -> BlockId {
        let source = self.edge(e).source;
        let slot = self
            .block(source)
            .outs
            .iter()
            .position(|&id| id == e)
            .unwrap();
        let region = self.block(source).parent;
        let b = self.add_block(region, label, properties);
        self.set_edge_source(e, b);
        self.insert_successor(source, slot, b, &[]);
        b
    }

    /// Put the blocks of `splits`, (source, block) in the order [`Self::split_edge_unplaced`]
    /// made them, where [`Self::split_edge`] would have: each directly after its source, so the
    /// later of two splits of one source comes first. They are the last blocks of their region;
    /// their sources are not among them.
    pub fn place_split_blocks(&mut self, region: RegionId, splits: &[(BlockId, BlockId)]) {
        if splits.is_empty() {
            return;
        }
        let mut after: crate::hash::HashMap<BlockId, Vec<BlockId>> = Default::default();
        for &(source, block) in splits {
            after.entry(source).or_default().push(block);
        }
        let blocks = &mut self.regions[region.index()].blocks;
        let kept = blocks.len() - splits.len();
        debug_assert!(
            blocks[kept..]
                .iter()
                .zip(splits)
                .all(|(&block, &(_, split))| block == split),
            "the split blocks last, in order"
        );
        let mut order = Vec::with_capacity(blocks.len());
        for &block in &blocks[..kept] {
            order.push(block);
            if let Some(new) = after.get(&block) {
                order.extend(new.iter().rev());
            }
        }
        assert_eq!(
            order.len(),
            blocks.len(),
            "every split block after its source"
        );
        *blocks = order;
    }
}
