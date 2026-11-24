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
                if module.value(value)?.ty == Type::Token {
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

/// While this guard lives, [`Module::loop_info`] finds loops as Python's `function_loops`
/// does (`graph.loops.compute_loopinfo`): every cyclic strongly connected component is a loop,
/// its header the first of its blocks a depth-first walk from the entry reaches, and removing
/// the header gives the loops in it. On a reducible graph these are the natural loops; an
/// irreducible cycle is a loop too, whose header need not dominate its blocks. Strength
/// reduction works on these, as Python's does at the pinned revision; everything else keeps
/// the natural loops.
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
        let cfg = self.control_flow_graph(function)?;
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
        let mut loops = Vec::new();
        let positions: HashMap<_, _> = cfg
            .blocks()
            .iter()
            .enumerate()
            .map(|(i, &b)| (b, i))
            .collect();
        if cycles {
            let data = Arc::new(self.cycle_loop_data(&cfg, &positions)?);
            let _ = cell.set(Arc::clone(&data));
            return Ok(LoopInfo {
                cfg,
                dominance,
                data,
            });
        }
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
                loops.push(self.loop_of(&cfg, &positions, header, members, tails)?);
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
        let data = Arc::new(LoopData {
            loops,
            headers,
            innermost,
        });
        let _ = cell.set(Arc::clone(&data));
        Ok(LoopInfo {
            cfg,
            dominance,
            data,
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

    /// The loops of Python's `function_loops`, in its order: by the blocks that first reach
    /// them, a block's innermost loop before the loops around it.
    fn cycle_loop_data(
        &self,
        cfg: &ControlFlowGraph<'_>,
        positions: &HashMap<BlockId, usize>,
    ) -> Result<LoopData, IrError> {
        let mut loops: Vec<Loop> = Vec::new();
        let mut headers = HashMap::new();
        let mut innermost = HashMap::new();
        let Some(entry) = cfg.entry() else {
            return Ok(LoopData {
                loops,
                headers,
                innermost,
            });
        };
        let info = crate::graph::loops::compute_loopinfo(
            entry,
            |block| cfg.predecessors(block).unwrap().to_vec(),
            |block| cfg.successors(block).unwrap().to_vec(),
        );
        let mut seen = HashSet::new();
        for &block in cfg.blocks() {
            let Some(&first) = info.node_to_loop.get(&block) else {
                continue;
            };
            if info.loops[first.0].depth > 0 {
                innermost.insert(block, info.header(first));
            }
            let mut current = Some(first);
            while let Some(id) = current {
                let data = &info.loops[id.0];
                if data.depth == 0 {
                    break;
                }
                if seen.insert(id) {
                    let header = info.header(id);
                    let members: HashSet<BlockId> = info.nodes_in(id).into_iter().collect();
                    let tails: Vec<BlockId> = cfg
                        .predecessors(header)?
                        .iter()
                        .copied()
                        .filter(|pred| members.contains(pred))
                        .collect();
                    let mut loop_ = self.loop_of(cfg, positions, header, members, tails)?;
                    loop_.depth = data.depth;
                    loop_.parent = data
                        .parent
                        .filter(|parent| info.loops[parent.0].depth > 0)
                        .map(|parent| info.header(parent));
                    headers.insert(header, loops.len());
                    loops.push(loop_);
                }
                current = data.parent;
            }
        }
        Ok(LoopData {
            loops,
            headers,
            innermost,
        })
    }
}
