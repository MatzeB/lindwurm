//! Natural loops discovered from dominance backedges, with module ownership.
use super::*;
use std::sync::Arc;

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
    data: Arc<LoopData>,
}

/// The natural loops of one control flow graph: its own data, shared by the views of the same
/// graph (`CfgData`).
#[derive(Debug)]
pub(super) struct LoopData {
    loops: Vec<Loop>,
    headers: HashMap<BlockId, usize>,
    innermost: HashMap<BlockId, BlockId>,
}
impl LoopInfo<'_> {
    /// The graph of these loops, kept for [`Module::held_loop_info`].
    pub fn hold(&self) -> HeldGraph {
        self.cfg.hold()
    }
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
        &self.data.loops
    }
    fn check_block(&self, block: BlockId) -> Result<(), IrError> {
        if self.cfg.module.block(block)?.parent != self.function() {
            return Err(IrError::CrossFunction);
        }
        Ok(())
    }
    pub fn loop_for_header(&self, header: BlockId) -> Result<Option<&Loop>, IrError> {
        self.check_block(header)?;
        Ok(self
            .data
            .headers
            .get(&header)
            .map(|&index| &self.data.loops[index]))
    }
    /// The place of a loop in [`LoopInfo::loops`].
    pub fn loop_index(&self, header: BlockId) -> Option<usize> {
        self.data.headers.get(&header).copied()
    }
    pub fn innermost_loop(&self, block: BlockId) -> Result<Option<&Loop>, IrError> {
        self.check_block(block)?;
        Ok(self
            .data
            .innermost
            .get(&block)
            .map(|header| &self.data.loops[self.data.headers[header]]))
    }

    /// Whether a natural loop's ordinary reachable result uses are closed by
    /// exit PHIs. PHI value uses occur in their incoming predecessor blocks;
    /// metadata/debug references and unreachable uses do not require closure.
    /// Tokens are excluded, following LLVM's default isLCSSAForm convention.
    /// None means the block is not a natural-loop header. This is a form query,
    /// separate from type, PHI multiplicity and SSA dominance verification.
    pub fn is_lcssa_form(&self, header: BlockId) -> Result<Option<bool>, IrError> {
        let Some(natural) = self.loop_for_header(header)? else {
            return Ok(None);
        };
        let module = self.cfg.module;
        let tree = self.dominance.dominator_tree().unwrap();
        for &block in natural.blocks() {
            for &id in module.block(block)?.instructions() {
                let Some(value) = module.instruction(id)?.result else {
                    continue;
                };
                if *module.value_type(value)? == Type::Token {
                    continue;
                }
                for use_ in module.value_uses(value)? {
                    let OperandOwner::Instruction(user) = use_.owner else {
                        continue;
                    };
                    let user = module.instruction(user)?;
                    let location = if user.opcode == Opcode::Phi {
                        let slot = *user
                            .operands()
                            .get(use_.index | 1)
                            .ok_or(IrError::InvalidPhi)?;
                        let predecessor = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                        let ValueKind::Block(block) = module.value(predecessor)?.kind else {
                            return Err(IrError::InvalidPhi);
                        };
                        block
                    } else {
                        user.parent
                    };
                    if tree.is_reachable(location) && !natural.contains(location) {
                        return Ok(Some(false));
                    }
                }
            }
        }
        Ok(Some(true))
    }
}

thread_local! {
    static CYCLE_LOOPS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// While this guard lives, [`Module::loop_info`] lists the natural loops in the order of Python's
/// `function_loops`: by the blocks that first reach them, a block's innermost loop before the
/// loops around it. Strength reduction works on them in that order.
pub struct CycleLoops(bool);
impl CycleLoops {
    pub fn enable() -> Self {
        Self(CYCLE_LOOPS.with(|cell| cell.replace(true)))
    }
}
impl Drop for CycleLoops {
    fn drop(&mut self) {
        CYCLE_LOOPS.with(|cell| cell.set(self.0));
    }
}

impl Module {
    /// Analyze linked CFG targets and final-position terminators, permitting
    /// staged ordinary body operands.
    /// Reachable edges whose destinations dominate their sources seed natural
    /// loops; reverse traversal unions their bodies. Dead cycles are omitted.
    pub fn loop_info(&self, function: FunctionId) -> Result<LoopInfo<'_>, IrError> {
        self.loop_info_of(self.control_flow_graph(function)?)
    }

    /// The loops of the graph `held` was taken from, which must not have changed since.
    pub fn held_loop_info(&self, held: &HeldGraph) -> Result<LoopInfo<'_>, IrError> {
        self.loop_info_of(self.held_control_flow_graph(held)?)
    }

    fn loop_info_of<'m>(&'m self, cfg: ControlFlowGraph<'m>) -> Result<LoopInfo<'m>, IrError> {
        if let Some(entry) = cfg.entry()
            && !cfg.predecessors(entry)?.is_empty()
        {
            return Err(IrError::InvalidEntryBlock);
        }
        let dominance = cfg.dominance_info()?;
        let cycles = CYCLE_LOOPS.with(std::cell::Cell::get);
        let cell = if cycles {
            &cfg.data.cycle_loops
        } else {
            &cfg.data.loops
        };
        if let Some(data) = cell.get() {
            return Ok(LoopInfo {
                data: Arc::clone(data),
                cfg,
                dominance,
            });
        }
        let positions: HashMap<_, _> = cfg
            .blocks()
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i))
            .collect();
        let natural = self.natural_loop_data(&cfg, &positions, &dominance)?;
        let data = Arc::new(if cycles {
            python_order(cfg.blocks(), natural)
        } else {
            natural
        });
        let _ = cell.set(Arc::clone(&data));
        Ok(LoopInfo {
            cfg,
            dominance,
            data,
        })
    }

    /// The natural loops: reachable edges whose destinations dominate their sources seed them,
    /// and reverse traversal unions their bodies. By header in layout order.
    fn natural_loop_data(
        &self,
        cfg: &ControlFlowGraph<'_>,
        positions: &HashMap<BlockId, usize>,
        dominance: &DominanceInfo<'_>,
    ) -> Result<LoopData, IrError> {
        let mut loops = Vec::new();
        if let Some(tree) = dominance.dominator_tree() {
            let mut backedges: HashMap<BlockId, Vec<BlockId>> = HashMap::default();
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
                let mut members = HashSet::from_iter([header]);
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
                loops.push(self.loop_of(cfg, positions, header, members, tails)?);
            }
        }
        let headers: HashMap<_, _> = loops
            .iter()
            .enumerate()
            .map(|(index, loop_)| (loop_.header, index))
            .collect();
        let mut innermost = HashMap::default();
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
        Ok(LoopData {
            loops,
            headers,
            innermost,
        })
    }

    /// A loop of `header` and `members` with the edges into its header from inside (`tails`),
    /// before its place in the forest is known.
    fn loop_of(
        &self,
        cfg: &ControlFlowGraph<'_>,
        positions: &HashMap<BlockId, usize>,
        header: BlockId,
        members: HashSet<BlockId>,
        tails: Vec<BlockId>,
    ) -> Result<Loop, IrError> {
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
        let mut seen = HashSet::default();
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
        Ok(Loop {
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
        })
    }
}

/// The natural loops in the order of Python's `function_loops`: by the blocks that first reach
/// them, a block's innermost loop before the loops around it not listed yet.
fn python_order(blocks: &[BlockId], natural: LoopData) -> LoopData {
    let mut order = Vec::new();
    let mut seen = HashSet::default();
    for block in blocks {
        let mut current = natural.innermost.get(block).copied();
        while let Some(header) = current {
            if !seen.insert(header) {
                break;
            }
            order.push(header);
            current = natural.loops[natural.headers[&header]].parent;
        }
    }
    let LoopData {
        loops, innermost, ..
    } = natural;
    let mut by_header: HashMap<BlockId, Loop> = loops
        .into_iter()
        .map(|loop_| (loop_.header, loop_))
        .collect();
    let loops: Vec<Loop> = order
        .iter()
        .map(|header| by_header.remove(header).expect("a loop"))
        .collect();
    let headers = loops
        .iter()
        .enumerate()
        .map(|(index, loop_)| (loop_.header, index))
        .collect();
    LoopData {
        loops,
        headers,
        innermost,
    }
}
