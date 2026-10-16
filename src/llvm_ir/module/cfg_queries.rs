//! A function CFG with immutable module ownership and reusable adjacency lists.
use super::{BlockId, FunctionId, IrError, Module};
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use std::collections::{HashMap, HashSet};
use std::fmt;

/// Function-local adjacency built once and borrowed from an immutable module.
/// Successor/predecessor order and parallel edge occurrences are preserved.
/// The borrow prevents mutation while the view is in use. Terminator targets
/// must be linked; other instructions and inputs may still be under construction.
pub struct ControlFlowGraph<'a> {
    pub(super) module: &'a Module,
    function: FunctionId,
    blocks: &'a [BlockId],
    successors: HashMap<BlockId, Vec<BlockId>>,
    predecessors: HashMap<BlockId, Vec<BlockId>>,
}

impl fmt::Debug for ControlFlowGraph<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ControlFlowGraph")
            .field("function", &self.function)
            .field("blocks", &self.blocks)
            .field("successors", &self.successors)
            .field("predecessors", &self.predecessors)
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
        self.successors
            .get(&block)
            .map(Vec::as_slice)
            .ok_or(IrError::CrossFunction)
    }

    /// Sources in function block order, preserving parallel edge occurrences.
    pub fn predecessors(&self, block: BlockId) -> Result<&[BlockId], IrError> {
        self.module.block(block)?;
        self.predecessors
            .get(&block)
            .map(Vec::as_slice)
            .ok_or(IrError::CrossFunction)
    }

    pub fn dominator_tree(&self) -> Option<DominatorTree<BlockId>> {
        Some(compute_dominator_tree(
            self.entry()?,
            |block| self.predecessors[&block].clone(),
            |block| self.successors[&block].clone(),
        ))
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
        let mut seen = HashSet::new();
        let mut pending: Vec<_> = self.entry().into_iter().collect();
        while let Some(block) = pending.pop() {
            if !seen.insert(block) {
                continue;
            }
            for (index, &successor) in self.successors[&block].iter().enumerate() {
                if block != source || index != edge {
                    pending.push(successor)
                }
            }
        }
        Ok(seen)
    }
}

impl Module {
    pub fn control_flow_graph(
        &self,
        function: FunctionId,
    ) -> Result<ControlFlowGraph<'_>, IrError> {
        let blocks = self.function(function)?.blocks();
        let mut successors = HashMap::new();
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
        Ok(ControlFlowGraph {
            module: self,
            function,
            blocks,
            successors,
            predecessors,
        })
    }
}
