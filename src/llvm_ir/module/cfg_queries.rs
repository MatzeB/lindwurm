//! A function CFG with immutable module ownership and reusable adjacency lists.
use super::loop_queries::LoopData;
use super::{BlockId, FunctionId, IrError, Module, Opcode};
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
    /// The graph itself, by which a later request recognizes it: for each block of the function
    /// in layout order its slot, the number of its successors (twice, plus whether its
    /// terminator is one a preheader may end in) and the successors' slots.
    signature: Vec<usize>,
    successors: HashMap<BlockId, Vec<BlockId>>,
    predecessors: HashMap<BlockId, Vec<BlockId>>,
    tree: OnceLock<Option<DominatorTree<BlockId>>>,
    pub(super) loops: OnceLock<Arc<LoopData>>,
    /// The loops as Python's `function_loops` finds them ([`CycleLoops`]).
    pub(super) cycle_loops: OnceLock<Arc<LoopData>>,
}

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
    pub fn function(&self) -> FunctionId {
        self.function
    }
    pub fn entry(&self) -> Option<BlockId> {
        self.blocks.first().copied()
    }
    pub fn blocks(&self) -> &[BlockId] {
        self.blocks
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
                    |block| self.data.predecessors[&block].clone(),
                    |block| self.data.successors[&block].clone(),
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
        let blocks = self.function(function)?.blocks();
        let mut signature = Vec::with_capacity(blocks.len() * 4);
        for &block in blocks {
            let data = self.block(block)?;
            if data.parent != function {
                return Err(IrError::CrossFunction);
            }
            let targets = self.successors(block)?;
            let hoistable = data.instructions().last().is_some_and(|&terminator| {
                self.instruction(terminator).is_ok_and(|instruction| {
                    matches!(
                        instruction.opcode,
                        Opcode::Br | Opcode::Switch | Opcode::IndirectBr
                    )
                })
            });
            signature.push(block.slot);
            signature.push(targets.len() * 2 + usize::from(hoistable));
            signature.extend(targets.iter().map(|target| target.slot));
        }
        Ok(signature)
    }

    pub fn control_flow_graph(
        &self,
        function: FunctionId,
    ) -> Result<ControlFlowGraph<'_>, IrError> {
        // A graph that cannot be written down fails below as it always did.
        let signature = self.cfg_signature(function).ok();
        if let Some(signature) = &signature
            && let Some((cached, data)) = &*self.analyses.0.lock().unwrap()
            && *cached == function
            && data.signature == *signature
        {
            return Ok(ControlFlowGraph {
                module: self,
                function,
                blocks: self.function(function)?.blocks(),
                data: Arc::clone(data),
            });
        }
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
            loops: OnceLock::new(),
            cycle_loops: OnceLock::new(),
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
