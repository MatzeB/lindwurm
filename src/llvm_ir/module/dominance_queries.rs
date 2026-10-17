//! Reusable value availability at ordinary instruction and PHI-edge uses.
use super::{
    BlockId, ControlFlowGraph, FunctionId, InstructionId, IrError, Module, Opcode, OperandId,
    OperandOwner, ValueId, ValueKind,
};
use crate::graph::dominance::DominatorTree;
use std::collections::HashMap;

/// Immutable module-borrowed analysis. Instruction positions and invoke edge
/// dominance are computed once. Rebuild after changing the borrowed IR.
#[derive(Debug)]
pub struct DominanceInfo<'a> {
    module: &'a Module,
    function: FunctionId,
    tree: Option<DominatorTree<BlockId>>,
    positions: HashMap<InstructionId, usize>,
    invoke_edges: HashMap<InstructionId, (BlockId, bool)>,
}

impl<'a> ControlFlowGraph<'a> {
    pub fn dominance_info(&self) -> Result<DominanceInfo<'a>, IrError> {
        let module = self.module;
        let tree = self.dominator_tree();
        let mut positions = HashMap::new();
        let mut invoke_edges = HashMap::new();
        for &block in self.blocks() {
            for (position, &id) in module.block(block)?.instructions().iter().enumerate() {
                positions.insert(id, position);
                let instruction = module.instruction(id)?;
                if instruction.opcode.is_terminator()
                    && position + 1 != module.block(block)?.instructions().len()
                {
                    return Err(IrError::BrokenLink);
                }
                if instruction.opcode != Opcode::Invoke || instruction.result.is_none() {
                    continue;
                }
                let Some(tree) = &tree else { continue };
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
        Ok(DominanceInfo {
            module,
            function: self.function(),
            tree,
            positions,
            invoke_edges,
        })
    }
}

impl Module {
    pub fn dominance_info(&self, function: FunctionId) -> Result<DominanceInfo<'_>, IrError> {
        self.control_flow_graph(function)?.dominance_info()
    }
}

impl DominanceInfo<'_> {
    pub fn function(&self) -> FunctionId {
        self.function
    }
    pub fn dominator_tree(&self) -> Option<&DominatorTree<BlockId>> {
        self.tree.as_ref()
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
        if successor_index >= self.module.successors(source)?.len() {
            return Err(IrError::InvalidEdgeSelection);
        }
        let tree = self.tree.as_ref().ok_or(IrError::InvalidDominanceUse)?;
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
        if user.operands().get(operand.index) != Some(&slot) {
            return Err(IrError::BrokenLink);
        }
        let use_block = if user.opcode == Opcode::Phi {
            let incoming = *user
                .operands()
                .get(operand.index | 1)
                .ok_or(IrError::InvalidPhi)?;
            let incoming = self
                .module
                .operand(incoming)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let ValueKind::Block(block) = self.module.value(incoming)?.kind else {
                return Err(IrError::InvalidPhi);
            };
            if self.module.block(block)?.parent != self.function {
                return Err(IrError::CrossFunction);
            }
            block
        } else {
            user.parent
        };
        let Some(tree) = &self.tree else {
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
        let producer_position = self
            .positions
            .get(&producer_id)
            .ok_or(IrError::BrokenLink)?;
        let user_position = self.positions.get(&user_id).ok_or(IrError::BrokenLink)?;
        Ok(producer_position < user_position)
    }
}
