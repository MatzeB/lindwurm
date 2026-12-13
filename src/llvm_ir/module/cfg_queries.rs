//! A function CFG with immutable module ownership and reusable adjacency lists.
use super::loop_queries::LoopData;
use super::{BlockId, FunctionId, IrError, Module, Opcode, ValueKind};
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::hash::{HashMap, HashSet};
use std::fmt;
use std::sync::{Arc, Mutex, OnceLock};

/// What the analyses of one function's control flow graph own: the adjacency lists and, made on
/// first use, the dominator tree and the natural loops. Nothing here refers to the module, so
/// the data outlives the borrowed views ([`ControlFlowGraph`], `DominanceInfo`, `LoopInfo`) and
/// the module keeps it ([`AnalysisCache`]) for as long as the graph stays the same.
#[derive(Debug)]
pub(super) struct CfgData {
    /// The graph itself, by which a later request recognizes it (`cfg_signature_with`).
    signature: Vec<usize>,
    successors: HashMap<BlockId, Vec<BlockId>>,
    predecessors: HashMap<BlockId, Vec<BlockId>>,
    tree: OnceLock<Option<DominatorTree<BlockId>>>,
    /// Each block's index in the function's layout, which is part of the graph.
    positions: OnceLock<HashMap<BlockId, usize>>,
    /// Per invoke with a result, its normal destination and whether that edge dominates it,
    /// made on the first dominance query (`DominanceInfo`). An error is the graph's.
    pub(super) invoke_edges: OnceLock<Result<Arc<InvokeEdges>, IrError>>,
    pub(super) loops: OnceLock<Arc<LoopData>>,
    /// The loops as Python's `function_loops` finds them ([`CycleLoops`]).
    pub(super) cycle_loops: OnceLock<Arc<LoopData>>,
}

/// Per invoke, its normal destination and whether its normal edge dominates that destination.
pub(super) type InvokeEdges = HashMap<super::InstructionId, (BlockId, bool)>;

impl CfgData {
    pub(super) fn successors(&self) -> &HashMap<BlockId, Vec<BlockId>> {
        &self.successors
    }
    /// The dominator tree, once a view has asked for it.
    pub(super) fn tree(&self) -> Option<&DominatorTree<BlockId>> {
        self.tree.get().and_then(Option::as_ref)
    }
}

/// The control flow analyses of the function analysed last, kept by the module. A request for
/// the same function whose blocks and edges are the same takes them again: edits that leave
/// the graph alone (new arithmetic, operands, moved instructions) do not make the dominator
/// tree and the loops anew. The graph is compared, not a change counter, so no edit can leave
/// stale analyses behind.
#[derive(Default)]
pub(super) struct AnalysisCache(Mutex<Option<(FunctionId, Arc<CfgData>)>>);

thread_local! {
    static KEPT_GRAPH: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// While this guard lives, the cached graph of a function counts as its graph until the function
/// has another number of blocks or [`Module::forget_graph`] is called: Python's `FunctionCFG`, for
/// strength reduction, which changes the graph only by splitting edges. Without it every query
/// compares the whole graph, quadratic in a function with many loops. Dev builds still compare.
pub struct KeptGraph(bool);
impl KeptGraph {
    pub fn enable() -> Self {
        Self(KEPT_GRAPH.with(|cell| cell.replace(true)))
    }
}
impl Drop for KeptGraph {
    fn drop(&mut self) {
        KEPT_GRAPH.with(|cell| cell.set(self.0));
    }
}

/// A function's control flow graph as it was taken, for a caller that knows the graph has not
/// changed since (Python's strength reduction keeps its loops and dominators through the plan
/// of a loop and makes them anew where it splits an edge). [`Module::held_control_flow_graph`]
/// gives it back without comparing it with the function; dev builds compare it.
#[derive(Clone, Debug)]
pub struct HeldGraph {
    function: FunctionId,
    data: Arc<CfgData>,
}
impl HeldGraph {
    pub fn function(&self) -> FunctionId {
        self.function
    }
}

impl fmt::Debug for AnalysisCache {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        // Not part of the module's state: the same text whatever is cached.
        f.write_str("AnalysisCache")
    }
}

/// Function-local adjacency built once and borrowed from an immutable module.
/// Successor/predecessor order and parallel edge occurrences are preserved.
/// The borrow prevents mutation while the view is in use. Terminator targets
/// must be linked; other instructions and inputs may still be under construction.
pub struct ControlFlowGraph<'a> {
    pub(super) module: &'a Module,
    function: FunctionId,
    blocks: &'a [BlockId],
    pub(super) data: Arc<CfgData>,
}

impl fmt::Debug for ControlFlowGraph<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ControlFlowGraph")
            .field("function", &self.function)
            .field("blocks", &self.blocks)
            .field("successors", &self.data.successors)
            .field("predecessors", &self.data.predecessors)
            .finish()
    }
}

impl ControlFlowGraph<'_> {
    /// The graph, kept for [`Module::held_control_flow_graph`].
    pub fn hold(&self) -> HeldGraph {
        HeldGraph {
            function: self.function,
            data: Arc::clone(&self.data),
        }
    }
    pub fn function(&self) -> FunctionId {
        self.function
    }
    pub fn entry(&self) -> Option<BlockId> {
        self.blocks.first().copied()
    }
    pub fn blocks(&self) -> &[BlockId] {
        self.blocks
    }
    /// Each block's index in [`Self::blocks`], made on first use (Python's
    /// `FunctionCFG.positions`).
    pub fn positions(&self) -> &HashMap<BlockId, usize> {
        self.data.positions.get_or_init(|| {
            let blocks = self.blocks.iter().enumerate();
            blocks.map(|(index, &block)| (block, index)).collect()
        })
    }

    /// Targets in terminator operand order, including parallel occurrences.
    pub fn successors(&self, block: BlockId) -> Result<&[BlockId], IrError> {
        self.module.block(block)?;
        self.data
            .successors
            .get(&block)
            .map(Vec::as_slice)
            .ok_or(IrError::CrossFunction)
    }

    /// Sources in function block order, preserving parallel edge occurrences.
    pub fn predecessors(&self, block: BlockId) -> Result<&[BlockId], IrError> {
        self.module.block(block)?;
        self.data
            .predecessors
            .get(&block)
            .map(Vec::as_slice)
            .ok_or(IrError::CrossFunction)
    }

    /// The dominator tree, made on first use and shared with later views of the same graph.
    pub fn dominator_tree(&self) -> Option<&DominatorTree<BlockId>> {
        self.data
            .tree
            .get_or_init(|| {
                Some(compute_dominator_tree(
                    self.entry()?,
                    |block| self.data.predecessors[&block].iter().copied(),
                    |block| self.data.successors[&block].iter().copied(),
                ))
            })
            .as_ref()
    }

    /// Reachable blocks if one successor occurrence is omitted. Other parallel
    /// occurrences remain. This is an analysis query and does not edit the IR.
    pub fn reachable_without_edge(
        &self,
        source: BlockId,
        edge: usize,
    ) -> Result<HashSet<BlockId>, IrError> {
        if edge >= self.successors(source)?.len() {
            return Err(IrError::InvalidEdgeSelection);
        }
        let mut seen = HashSet::default();
        let mut pending: Vec<_> = self.entry().into_iter().collect();
        while let Some(block) = pending.pop() {
            if !seen.insert(block) {
                continue;
            }
            for (index, &successor) in self.data.successors[&block].iter().enumerate() {
                if block != source || index != edge {
                    pending.push(successor)
                }
            }
        }
        Ok(seen)
    }
}

impl Module {
    /// The graph of `function` as [`CfgData::signature`] writes it down.
    fn cfg_signature(&self, function: FunctionId) -> Result<Vec<usize>, IrError> {
        let mut signature = Vec::with_capacity(self.function(function)?.blocks().len() * 5);
        self.cfg_signature_with(function, |item| {
            signature.push(item);
            true
        })?;
        Ok(signature)
    }

    /// Whether `function` has the graph `cached` writes down (`cfg_signature_with`), read
    /// from the arenas directly: on a cache hit this walks every block, for every query of the
    /// graph. A `br`, `ret` or `unreachable` gives its targets by its operands; other
    /// terminators go the general way. Anything that does not match makes the graph anew,
    /// where it is checked in full.
    fn cfg_signature_matches(&self, function: FunctionId, cached: &[usize]) -> bool {
        let Ok(owner) = self.function(function) else {
            return false;
        };
        let mut at = 0;
        let mut next = |want: usize| {
            let same = cached.get(at) == Some(&want);
            at += 1;
            same
        };
        for &block in owner.blocks() {
            let Some(Some(data)) = self.blocks.get(block.slot()) else {
                return false;
            };
            if data.parent != function {
                return false;
            }
            let Some(&terminator) = data.instructions.last() else {
                return false;
            };
            let Some(Some(instruction)) = self.instructions.get(terminator.slot()) else {
                return false;
            };
            if !next(block.slot()) || !next(terminator.slot()) {
                return false;
            }
            let hoistable = matches!(
                instruction.opcode,
                Opcode::Br | Opcode::Switch | Opcode::IndirectBr
            );
            let operands = self.payloads.operands(instruction.operands);
            let quick: Option<&[usize]> =
                match (instruction.opcode, operands.len(), instruction.result) {
                    (Opcode::Br, 1, None) => Some(&[0]),
                    (Opcode::Br, 3, None) => Some(&[1, 2]),
                    (Opcode::Ret, 0 | 1, None) | (Opcode::Unreachable, 0, None) => Some(&[]),
                    _ => None,
                };
            let count = if let Some(indices) = quick {
                for &index in indices {
                    let target = self
                        .operands
                        .get(operands[index].slot())
                        .and_then(|operand| operand.value)
                        .and_then(|value| self.values.get(value.slot()))
                        .and_then(|value| match value.kind {
                            ValueKind::Block(target) => Some(target),
                            _ => None,
                        });
                    match target {
                        Some(target) if next(target.slot()) => {}
                        _ => return false,
                    }
                }
                indices.len()
            } else {
                let mut count = 0;
                let mut going = true;
                if self
                    .each_successor(block, |target| {
                        count += 1;
                        going = going && next(target.slot());
                    })
                    .is_err()
                    || !going
                {
                    return false;
                }
                count
            };
            if !next(
                count * 4 + usize::from(hoistable) + 2 * usize::from(instruction.result.is_some()),
            ) {
                return false;
            }
        }
        at == cached.len()
    }

    /// Give the items of the signature to `item`, which may stop the walk by returning false:
    /// whether it ran to the end. For each block in layout order: its slot, its terminator's,
    /// the successors' slots, and their number (four times, plus whether the terminator is one a
    /// preheader may end in, plus twice whether it has a result); read from the end, the items
    /// say the graph. The terminator stands for what [`DominanceInfo`] keeps of it (an invoke's
    /// normal edge): a new terminator is a new graph.
    ///
    /// [`DominanceInfo`]: super::DominanceInfo
    fn cfg_signature_with(
        &self,
        function: FunctionId,
        mut item: impl FnMut(usize) -> bool,
    ) -> Result<bool, IrError> {
        for &block in self.function(function)?.blocks() {
            let data = self.block(block)?;
            if data.parent != function {
                return Err(IrError::CrossFunction);
            }
            let terminator = *data.instructions().last().ok_or(IrError::BrokenLink)?;
            let instruction = self.instruction(terminator)?;
            let hoistable = matches!(
                instruction.opcode,
                Opcode::Br | Opcode::Switch | Opcode::IndirectBr
            );
            if !item(block.slot()) || !item(terminator.slot()) {
                return Ok(false);
            }
            let mut count = 0;
            let mut going = true;
            self.each_successor(block, |target| {
                count += 1;
                going = going && item(target.slot());
            })?;
            if !going
                || !item(
                    count * 4
                        + usize::from(hoistable)
                        + 2 * usize::from(instruction.result.is_some()),
                )
            {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// The graph `held` was taken from, which must not have changed since.
    pub fn held_control_flow_graph(
        &self,
        held: &HeldGraph,
    ) -> Result<ControlFlowGraph<'_>, IrError> {
        if cfg!(debug_assertions) {
            assert!(
                self.cfg_signature_matches(held.function, &held.data.signature),
                "a held control flow graph that changed"
            );
        }
        Ok(ControlFlowGraph {
            module: self,
            function: held.function,
            blocks: self.function(held.function)?.blocks(),
            data: Arc::clone(&held.data),
        })
    }

    /// Whether `data` is the graph of `function` by the rule of [`KeptGraph`].
    fn keeps_graph(&self, function: FunctionId, data: &CfgData) -> Result<bool, IrError> {
        let kept = KEPT_GRAPH.with(std::cell::Cell::get)
            && data.successors.len() == self.function(function)?.blocks().len();
        if cfg!(debug_assertions) && kept {
            assert!(
                self.cfg_signature_matches(function, &data.signature),
                "a kept control flow graph that changed"
            );
        }
        Ok(kept)
    }

    /// The graph of a function changes while a [`KeptGraph`] lives: find it again when asked.
    pub fn forget_graph(&mut self) {
        *self.analyses.0.lock().unwrap() = None;
    }

    pub fn control_flow_graph(
        &self,
        function: FunctionId,
    ) -> Result<ControlFlowGraph<'_>, IrError> {
        // The cached graph is compared with the function's as it is, item by item.
        if let Some((cached, data)) = &*self.analyses.0.lock().unwrap()
            && *cached == function
            && (self.keeps_graph(function, data)?
                || self.cfg_signature_matches(function, &data.signature))
        {
            return Ok(ControlFlowGraph {
                module: self,
                function,
                blocks: self.function(function)?.blocks(),
                data: Arc::clone(data),
            });
        }
        // A graph that cannot be written down fails below as it always did.
        let signature = self.cfg_signature(function).ok();
        let blocks = self.function(function)?.blocks();
        let mut successors = HashMap::default();
        let mut predecessors: HashMap<_, Vec<_>> = blocks
            .iter()
            .copied()
            .map(|block| (block, Vec::new()))
            .collect();
        for &block in blocks {
            if self.block(block)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            let targets = self.successors(block)?;
            for &target in &targets {
                predecessors
                    .get_mut(&target)
                    .ok_or(IrError::CrossFunction)?
                    .push(block);
            }
            successors.insert(block, targets);
        }
        let data = Arc::new(CfgData {
            signature: signature.unwrap_or_default(),
            successors,
            predecessors,
            tree: OnceLock::new(),
            positions: OnceLock::new(),
            loops: OnceLock::new(),
            cycle_loops: OnceLock::new(),
            invoke_edges: OnceLock::new(),
        });
        // A function without blocks has nothing worth keeping.
        if !data.signature.is_empty() {
            *self.analyses.0.lock().unwrap() = Some((function, Arc::clone(&data)));
        }
        Ok(ControlFlowGraph {
            module: self,
            function,
            blocks,
            data,
        })
    }
}
