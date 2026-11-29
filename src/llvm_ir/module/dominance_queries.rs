//! Reusable value availability at ordinary instruction and PHI-edge uses.
use super::cfg_queries::{CfgData, InvokeEdges};
use super::{
    BlockId, ControlFlowGraph, FunctionId, InstructionId, IrError, Module, Opcode, OperandId,
    OperandOwner, ValueId, ValueKind,
};
use crate::graph::dominance::DominatorTree;
use crate::hash::{HashMap, HashSet};
use std::cell::RefCell;
use std::collections::BinaryHeap;
use std::sync::Arc;

/// Immutable module-borrowed analysis. The CFG successors and the dominator tree are the
/// graph's own data, shared with other views of the same graph; invoke edge dominance is
/// computed once, and the positions of a block's instructions when one of them is first
/// compared. Rebuild after changing the IR.
#[derive(Debug)]
pub struct DominanceInfo<'a> {
    module: &'a Module,
    function: FunctionId,
    data: Arc<CfgData>,
    /// Positions within their blocks, of the blocks asked about so far.
    positions: RefCell<HashMap<InstructionId, usize>>,
    invoke_edges: Arc<InvokeEdges>,
}

impl<'a> ControlFlowGraph<'a> {
    pub fn dominance_info(&self) -> Result<DominanceInfo<'a>, IrError> {
        let edges = || self.scan_invoke_edges();
        let invoke_edges = self
            .data
            .invoke_edges
            .get_or_init(|| edges().map(Arc::new))
            .clone()?;
        // The cached edges are the graph's: a function with the same signature has the same
        // terminators. Dev builds check that the instructions still say so.
        if cfg!(debug_assertions) {
            assert_eq!(edges()?, *invoke_edges, "stale invoke edges");
        }
        Ok(DominanceInfo {
            module: self.module,
            function: self.function(),
            data: Arc::clone(&self.data),
            positions: RefCell::new(HashMap::default()),
            invoke_edges,
        })
    }

    /// Check that terminators end their blocks, and find the normal edges of the invokes.
    fn scan_invoke_edges(&self) -> Result<InvokeEdges, IrError> {
        let module = self.module;
        let tree = self.dominator_tree();
        let mut invoke_edges = HashMap::default();
        for &block in self.blocks() {
            self.successors(block)?;
            for (position, &id) in module.block(block)?.instructions().iter().enumerate() {
                let instruction = module.instruction(id)?;
                if instruction.opcode.is_terminator()
                    && position + 1 != module.block(block)?.instructions().len()
                {
                    return Err(IrError::BrokenLink);
                }
                if instruction.opcode != Opcode::Invoke || instruction.result.is_none() {
                    continue;
                }
                let Some(tree) = tree else { continue };
                if !tree.is_reachable(block) {
                    continue;
                }
                let normal = *self
                    .successors(block)?
                    .first()
                    .ok_or(IrError::InvalidCall)?;
                // An invoke's normal edge dominates its destination iff that
                // edge is unique and the destination dominates every other
                // reachable predecessor. Backedges from dominated blocks are OK.
                let mut occurrences = 0;
                let mut other_predecessors_dominated = true;
                for &predecessor in self.predecessors(normal)? {
                    if predecessor == block {
                        occurrences += 1;
                    } else if tree.is_reachable(predecessor) && !tree.dominates(normal, predecessor)
                    {
                        other_predecessors_dominated = false;
                    }
                }
                invoke_edges.insert(
                    id,
                    (normal, occurrences == 1 && other_predecessors_dominated),
                );
            }
        }
        Ok(invoke_edges)
    }
}

impl Module {
    pub fn dominance_info(&self, function: FunctionId) -> Result<DominanceInfo<'_>, IrError> {
        self.control_flow_graph(function)?.dominance_info()
    }

    /// The block where an instruction operand is used. Ordinary operands use
    /// their owner's block; PHI operands use their incoming predecessor block.
    /// Both value and label slots in a PHI pair denote that same edge. This
    /// query permits unfilled value slots, but requires filled predecessor
    /// slots and reciprocal owner links. Auxiliary/debug/constant owners return
    /// InvalidDominanceUse. No CFG reachability or type compatibility is implied.
    pub fn operand_use_block(&self, slot: OperandId) -> Result<BlockId, IrError> {
        let operand = self.operand(slot)?;
        let OperandOwner::Instruction(user) = operand.owner else {
            return Err(IrError::InvalidDominanceUse);
        };
        let user = self.instruction(user)?;
        if user.operands().get(operand.index) != Some(&slot) {
            return Err(IrError::BrokenLink);
        }
        if user.opcode != Opcode::Phi {
            return Ok(user.parent);
        }
        let incoming = *user
            .operands()
            .get(operand.index | 1)
            .ok_or(IrError::InvalidPhi)?;
        let incoming = self.operand(incoming)?.value.ok_or(IrError::BrokenLink)?;
        let ValueKind::Block(block) = self.value(incoming)?.kind else {
            return Err(IrError::InvalidPhi);
        };
        if self.block(block)?.parent != self.block(user.parent)?.parent {
            return Err(IrError::CrossFunction);
        }
        Ok(block)
    }
}

impl DominanceInfo<'_> {
    pub fn function(&self) -> FunctionId {
        self.function
    }
    pub fn dominator_tree(&self) -> Option<&DominatorTree<BlockId>> {
        self.data.tree()
    }

    /// The position of an instruction of this function within its block.
    fn position(&self, id: InstructionId) -> Result<usize, IrError> {
        if let Some(&position) = self.positions.borrow().get(&id) {
            return Ok(position);
        }
        let block = self
            .module
            .instruction(id)
            .map_err(|_| IrError::BrokenLink)?
            .parent;
        let data = self.module.block(block).map_err(|_| IrError::BrokenLink)?;
        if data.parent != self.function {
            return Err(IrError::BrokenLink);
        }
        let mut positions = self.positions.borrow_mut();
        for (position, &instruction) in data.instructions().iter().enumerate() {
            positions.insert(instruction, position);
        }
        positions.get(&id).copied().ok_or(IrError::BrokenLink)
    }

    fn check_block(&self, block: BlockId) -> Result<(), IrError> {
        if self.module.block(block)?.parent != self.function {
            return Err(IrError::CrossFunction);
        }
        Ok(())
    }

    /// Blocks with a reachable predecessor dominated by `block` which are not
    /// strictly dominated by `block`. Results are unique and in function layout
    /// order; unreachable blocks have an empty frontier. Parallel edges do not
    /// create duplicate frontier members. The dominator subtree is walked
    /// iteratively, without materializing all blocks' frontiers.
    pub fn dominance_frontier(&self, block: BlockId) -> Result<Vec<BlockId>, IrError> {
        self.check_block(block)?;
        let Some(tree) = self.data.tree() else {
            return Ok(Vec::new());
        };
        if !tree.is_reachable(block) {
            return Ok(Vec::new());
        }
        let mut members = HashSet::default();
        let mut pending = vec![block];
        while let Some(source) = pending.pop() {
            for &target in &self.data.successors()[&source] {
                if !tree.strictly_dominates(block, target) {
                    members.insert(target);
                }
            }
            pending.extend_from_slice(tree.children(source));
        }
        Ok(self
            .module
            .function(self.function)?
            .blocks()
            .iter()
            .copied()
            .filter(|b| members.contains(b))
            .collect())
    }

    /// Iterated dominance frontier of defining blocks, optionally pruned by
    /// blocks where the value is live on entry. This identifies PHI placement
    /// blocks, including defining blocks reached through a backedge. It does
    /// not insert PHIs or establish value availability on incoming edges.
    ///
    /// All inputs are scope checked, duplicates are ignored, unreachable seeds
    /// contribute nothing, and results follow function layout order. Liveness
    /// prunes both results and further propagation; Some(&[]) yields no PHIs.
    /// Uses a depth-priority dominator-subtree walk, following LLVM's IDF
    /// algorithm, without building potentially quadratic frontier tables.
    pub fn iterated_dominance_frontier(
        &self,
        definitions: &[BlockId],
        live_in: Option<&[BlockId]>,
    ) -> Result<Vec<BlockId>, IrError> {
        for &block in definitions.iter().chain(live_in.unwrap_or(&[])) {
            self.check_block(block)?;
        }
        let Some(tree) = self.data.tree() else {
            return Ok(Vec::new());
        };
        let definitions: HashSet<_> = definitions.iter().copied().collect();
        let live_in: Option<HashSet<_>> = live_in.map(|blocks| blocks.iter().copied().collect());
        let mut roots = BinaryHeap::new();
        let mut visited_subtrees = HashSet::default();
        for &block in &definitions {
            if tree.is_reachable(block) {
                roots.push((tree.depth(block), tree.node(block).pre));
                visited_subtrees.insert(block);
            }
        }
        let mut visited_frontiers = HashSet::default();
        let mut members = HashSet::default();
        while let Some((level, position)) = roots.pop() {
            let mut pending = vec![tree.preorder[position]];
            while let Some(source) = pending.pop() {
                for &target in &self.data.successors()[&source] {
                    if tree.depth(target) > level || !visited_frontiers.insert(target) {
                        continue;
                    }
                    if live_in.as_ref().is_some_and(|live| !live.contains(&target)) {
                        continue;
                    }
                    members.insert(target);
                    if !definitions.contains(&target) {
                        roots.push((tree.depth(target), tree.node(target).pre));
                    }
                }
                for &child in tree.children(source) {
                    if visited_subtrees.insert(child) {
                        pending.push(child);
                    }
                }
            }
        }
        Ok(self
            .module
            .function(self.function)?
            .blocks()
            .iter()
            .copied()
            .filter(|b| members.contains(b))
            .collect())
    }

    /// Whether a value can be an incoming PHI value on one existing successor
    /// occurrence. Indices follow CFG successor order, including parallel edges.
    /// An invoke result exists on its normal edge even when that edge does not
    /// dominate the destination; it does not exist on the unwind edge. Callbr
    /// results exist on all outgoing edges. Unreachable source edges permit
    /// local self/forward references, as ordinary PHI-use queries do. This checks
    /// availability, not the value's type or the legality of inserting a PHI.
    pub fn value_available_on_edge(
        &self,
        value: ValueId,
        source: BlockId,
        successor_index: usize,
    ) -> Result<bool, IrError> {
        let candidate = self.module.value(value)?;
        if self.module.block(source)?.parent != self.function
            || self
                .module
                .value_function(value)?
                .is_some_and(|f| f != self.function)
        {
            return Err(IrError::CrossFunction);
        }
        if successor_index >= self.data.successors()[&source].len() {
            return Err(IrError::InvalidEdgeSelection);
        }
        let tree = self.data.tree().ok_or(IrError::InvalidDominanceUse)?;
        if !tree.is_reachable(source) {
            return Ok(true);
        }
        let ValueKind::Instruction(producer_id) = candidate.kind else {
            return Ok(true);
        };
        let producer = self.module.instruction(producer_id)?;
        if !tree.is_reachable(producer.parent) {
            return Ok(false);
        }
        if producer.opcode == Opcode::Invoke {
            if producer.parent == source {
                return Ok(successor_index == 0);
            }
            let &(normal, dominates_normal) = self
                .invoke_edges
                .get(&producer_id)
                .ok_or(IrError::InvalidCall)?;
            return Ok(dominates_normal && tree.dominates(normal, source));
        }
        Ok(tree.dominates(producer.parent, source))
    }

    /// Availability at the ordinary insertion point immediately before an
    /// instruction, including instructions without operand slots. Unlike a
    /// PHI operand query, this denotes the PHI block rather than an incoming edge.
    pub fn value_available_before(
        &self,
        value: ValueId,
        before: InstructionId,
    ) -> Result<bool, IrError> {
        let candidate = self.module.value(value)?;
        let user = self.module.instruction(before)?;
        if self.module.block(user.parent)?.parent != self.function
            || self
                .module
                .value_function(value)?
                .is_some_and(|f| f != self.function)
        {
            return Err(IrError::CrossFunction);
        }
        let tree = self.data.tree().ok_or(IrError::InvalidDominanceUse)?;
        if !tree.is_reachable(user.parent) {
            return Ok(true);
        }
        let ValueKind::Instruction(producer_id) = candidate.kind else {
            return Ok(true);
        };
        let producer = self.module.instruction(producer_id)?;
        if !tree.is_reachable(producer.parent) {
            return Ok(false);
        }
        if producer.opcode == Opcode::Invoke {
            let &(normal, edge_dominates) = self
                .invoke_edges
                .get(&producer_id)
                .ok_or(IrError::InvalidCall)?;
            return Ok(edge_dominates && tree.dominates(normal, user.parent));
        }
        if producer.parent != user.parent {
            return Ok(tree.dominates(producer.parent, user.parent));
        }
        Ok(self.position(producer_id)? < self.position(before)?)
    }

    /// Whether a hypothetical ordinary result inserted immediately before
    /// `before` would dominate this operand use. Unlike value_available_before,
    /// the inserted result precedes the anchor itself. PHIs use incoming edges,
    /// including a terminator anchor in that predecessor. This is a dominance
    /// query only: it does not prove insertion legality or speculation safety.
    /// Non-instruction use owners return InvalidDominanceUse. Unreachable uses
    /// accept any point in the same function, matching value_dominates_use.
    pub fn insertion_point_dominates_use(
        &self,
        before: InstructionId,
        slot: OperandId,
    ) -> Result<bool, IrError> {
        let anchor = self.module.instruction(before)?;
        let use_block = self.module.operand_use_block(slot)?;
        if self.module.block(anchor.parent)?.parent != self.function
            || self.module.block(use_block)?.parent != self.function
        {
            return Err(IrError::CrossFunction);
        }
        let tree = self.data.tree().ok_or(IrError::InvalidDominanceUse)?;
        if !tree.is_reachable(use_block) {
            return Ok(true);
        }
        if !tree.is_reachable(anchor.parent) {
            return Ok(false);
        }
        if anchor.parent != use_block {
            return Ok(tree.dominates(anchor.parent, use_block));
        }
        let OperandOwner::Instruction(user) = self.module.operand(slot)?.owner else {
            return Err(IrError::InvalidDominanceUse);
        };
        if self.module.instruction(user)?.opcode == Opcode::Phi {
            return Ok(true);
        }
        Ok(self.position(before)? <= self.position(user)?)
    }

    /// Check whether a candidate value is available at an instruction operand.
    /// The slot need not be filled; this query does not check type compatibility.
    /// PHI operands use the end of their incoming predecessor (including label
    /// slots, which denote that same edge). Non-instruction operand owners return
    /// InvalidDominanceUse. Foreign/cross-function handles return their usual
    /// errors. Unreachable uses permit self/forward references, following LLVM.
    pub fn value_dominates_use(&self, value: ValueId, slot: OperandId) -> Result<bool, IrError> {
        let candidate = self.module.value(value)?;
        let operand = self.module.operand(slot)?;
        let OperandOwner::Instruction(user_id) = operand.owner else {
            return Err(IrError::InvalidDominanceUse);
        };
        let user = self.module.instruction(user_id)?;
        if self.module.block(user.parent)?.parent != self.function
            || self
                .module
                .value_function(value)?
                .is_some_and(|function| function != self.function)
        {
            return Err(IrError::CrossFunction);
        }
        let use_block = self.module.operand_use_block(slot)?;
        let Some(tree) = self.data.tree() else {
            return Err(IrError::InvalidDominanceUse);
        };
        if !tree.is_reachable(use_block) {
            return Ok(true);
        }
        let ValueKind::Instruction(producer_id) = candidate.kind else {
            return Ok(true);
        };
        let producer = self.module.instruction(producer_id)?;
        if !tree.is_reachable(producer.parent) {
            return Ok(false);
        }
        if producer.opcode == Opcode::Invoke {
            let &(normal, edge_dominates_normal) = self
                .invoke_edges
                .get(&producer_id)
                .ok_or(IrError::InvalidCall)?;
            if user.opcode == Opcode::Phi && use_block == producer.parent {
                return Ok(user.parent == normal);
            }
            return Ok(edge_dominates_normal && tree.dominates(normal, use_block));
        }
        // Callbr results, unlike invoke results, are available along every
        // outgoing edge and follow ordinary block/instruction dominance.
        if producer.parent != use_block {
            return Ok(tree.dominates(producer.parent, use_block));
        }
        if user.opcode == Opcode::Phi {
            return Ok(true);
        }
        let producer_position = self.position(producer_id)?;
        let user_position = self.position(user_id)?;
        Ok(producer_position < user_position)
    }
}
