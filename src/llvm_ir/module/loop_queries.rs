//! Natural loops discovered from dominance backedges, with module ownership.
use super::*;

/// A natural loop. Header block handles identify loops within this analysis;
/// membership includes nested loops. Block lists follow function layout.
#[derive(Debug)]
pub struct Loop {
    header: BlockId,
    blocks: Vec<BlockId>,
    members: HashSet<BlockId>,
    parent: Option<BlockId>,
    depth: usize,
    backedges: Vec<BlockId>,
    outside: Vec<BlockId>,
    preheader: Option<BlockId>,
    exits: Vec<BlockId>,
    dedicated_exits: bool,
}
impl Loop {
    pub fn header(&self) -> BlockId {
        self.header
    }
    pub fn blocks(&self) -> &[BlockId] {
        &self.blocks
    }
    pub fn contains(&self, block: BlockId) -> bool {
        self.members.contains(&block)
    }
    pub fn parent(&self) -> Option<BlockId> {
        self.parent
    }
    pub fn depth(&self) -> usize {
        self.depth
    }
    /// One source per backedge occurrence, including parallel edges.
    pub fn backedge_sources(&self) -> &[BlockId] {
        &self.backedges
    }
    pub fn outside_predecessors(&self) -> &[BlockId] {
        &self.outside
    }
    /// A unique outside block, even if it branches elsewhere or has parallel edges.
    pub fn predecessor(&self) -> Option<BlockId> {
        let &first = self.outside.first()?;
        self.outside.iter().all(|&b| b == first).then_some(first)
    }
    /// A hoistable outside predecessor with exactly one edge to the header.
    pub fn preheader(&self) -> Option<BlockId> {
        self.preheader
    }
    /// A unique backedge occurrence, rather than merely a unique source block.
    pub fn latch(&self) -> Option<BlockId> {
        (self.backedges.len() == 1).then(|| self.backedges[0])
    }
    pub fn exit_blocks(&self) -> &[BlockId] {
        &self.exits
    }
    pub fn has_dedicated_exits(&self) -> bool {
        self.dedicated_exits
    }
}

/// Immutable module-borrowed CFG, dominance and natural-loop forest, including
/// natural subloops within irreducible regions. Use CFG cycle analysis to
/// inspect irreducible regions themselves.
/// Rebuild after edits; the borrow prevents graph mutation while this view lives.
#[derive(Debug)]
pub struct LoopInfo<'a> {
    cfg: ControlFlowGraph<'a>,
    dominance: DominanceInfo<'a>,
    loops: Vec<Loop>,
    headers: HashMap<BlockId, usize>,
    innermost: HashMap<BlockId, BlockId>,
}
impl LoopInfo<'_> {
    pub fn function(&self) -> FunctionId {
        self.cfg.function()
    }
    pub fn control_flow_graph(&self) -> &ControlFlowGraph<'_> {
        &self.cfg
    }
    pub fn dominance_info(&self) -> &DominanceInfo<'_> {
        &self.dominance
    }
    /// Natural loops in function header-layout order; depth records nesting.
    pub fn loops(&self) -> &[Loop] {
        &self.loops
    }
    fn check_block(&self, block: BlockId) -> Result<(), IrError> {
        if self.cfg.module.block(block)?.parent != self.function() {
            return Err(IrError::CrossFunction);
        }
        Ok(())
    }
    pub fn loop_for_header(&self, header: BlockId) -> Result<Option<&Loop>, IrError> {
        self.check_block(header)?;
        Ok(self.headers.get(&header).map(|&index| &self.loops[index]))
    }
    pub fn innermost_loop(&self, block: BlockId) -> Result<Option<&Loop>, IrError> {
        self.check_block(block)?;
        Ok(self
            .innermost
            .get(&block)
            .map(|header| &self.loops[self.headers[header]]))
    }
}

impl Module {
    /// Analyze linked CFG targets and final-position terminators, permitting
    /// staged ordinary body operands.
    /// Reachable edges whose destinations dominate their sources seed natural
    /// loops; reverse traversal unions their bodies. Dead cycles are omitted.
    pub fn loop_info(&self, function: FunctionId) -> Result<LoopInfo<'_>, IrError> {
        let cfg = self.control_flow_graph(function)?;
        if let Some(entry) = cfg.entry()
            && !cfg.predecessors(entry)?.is_empty()
        {
            return Err(IrError::InvalidEntryBlock);
        }
        let dominance = cfg.dominance_info()?;
        let mut loops = Vec::new();
        let positions: HashMap<_, _> = cfg
            .blocks()
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i))
            .collect();
        if let Some(tree) = dominance.dominator_tree() {
            let mut backedges: HashMap<BlockId, Vec<BlockId>> = HashMap::new();
            for &source in cfg.blocks() {
                if !tree.is_reachable(source) {
                    continue;
                }
                for &target in cfg.successors(source)? {
                    if tree.dominates(target, source) {
                        backedges.entry(target).or_default().push(source);
                    }
                }
            }
            for &header in cfg.blocks() {
                let Some(tails) = backedges.remove(&header) else {
                    continue;
                };
                let mut members = HashSet::from([header]);
                let mut pending = tails.clone();
                while let Some(block) = pending.pop() {
                    if !members.insert(block) {
                        continue;
                    }
                    for &pred in cfg.predecessors(block)? {
                        if tree.is_reachable(pred) {
                            pending.push(pred);
                        }
                    }
                }
                let mut blocks: Vec<_> = members.iter().copied().collect();
                blocks.sort_by_key(|b| positions[b]);
                let outside: Vec<_> = cfg
                    .predecessors(header)?
                    .iter()
                    .copied()
                    .filter(|b| !members.contains(b))
                    .collect();
                let predecessor = outside
                    .first()
                    .copied()
                    .filter(|first| outside.iter().all(|b| b == first));
                let preheader = if let Some(pred) = predecessor {
                    let terminator = *self.block(pred)?.instructions().last().unwrap();
                    (cfg.successors(pred)? == [header]
                        && matches!(
                            self.instruction(terminator)?.opcode,
                            Opcode::Br | Opcode::Switch | Opcode::IndirectBr
                        ))
                    .then_some(pred)
                } else {
                    None
                };
                let mut exits = Vec::new();
                let mut seen = HashSet::new();
                for &block in &blocks {
                    for &target in cfg.successors(block)? {
                        if !members.contains(&target) && seen.insert(target) {
                            exits.push(target);
                        }
                    }
                }
                let dedicated_exits = exits.iter().all(|exit| {
                    cfg.predecessors(*exit)
                        .unwrap()
                        .iter()
                        .all(|pred| members.contains(pred))
                });
                loops.push(Loop {
                    header,
                    blocks,
                    members,
                    parent: None,
                    depth: 1,
                    backedges: tails,
                    outside,
                    preheader,
                    exits,
                    dedicated_exits,
                });
            }
        }
        let headers: HashMap<_, _> = loops
            .iter()
            .enumerate()
            .map(|(index, loop_)| (loop_.header, index))
            .collect();
        let mut innermost = HashMap::new();
        if let Some(tree) = dominance.dominator_tree() {
            let mut order: Vec<_> = (0..loops.len()).collect();
            order.sort_by_key(|&index| tree.depth(loops[index].header));
            for index in order {
                let parent = innermost.get(&loops[index].header).copied();
                loops[index].parent = parent;
                loops[index].depth = parent.map_or(1, |h| loops[headers[&h]].depth + 1);
                for &block in &loops[index].blocks {
                    innermost.insert(block, loops[index].header);
                }
            }
        }
        Ok(LoopInfo {
            cfg,
            dominance,
            loops,
            headers,
            innermost,
        })
    }
}
