//! Branches and returns (Python's `_isel_br` and `_isel_return`).
use super::{Result, Selected, Selector};
use crate::ir::{OperandOwner, OperationId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, LlvmType, add_mi_operand};
use crate::x86::builder::MachineBuilder;
use crate::x86::instructions::{JCC_1, JMP_1, RET64};

impl Selector<'_> {
    pub(super) fn select_br(&mut self, branch: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(branch).block.expect("a placed branch");
        let block = self.block(source_block);
        let edges = self.cx.block(source_block).outgoing().to_vec();
        if edges.len() == 1 {
            let dest = self.cx.edge(edges[0]).dest;
            self.jump_target(source_block, dest)?;
            MachineBuilder::new(JMP_1, block).build(self.cx)?;
            return Ok(Selected::Nothing);
        }
        let inputs = matchers::data_inputs(self.cx, branch);
        if edges.len() != 2 || inputs.len() != 1 {
            return Err("a branch has one successor or a condition and two".into());
        }
        let (ccode, eflags) = self.condition(inputs[0], block)?;
        // The taken edge first and the fallthrough edge second.
        let (taken, fallthrough) = (self.cx.edge(edges[0]).dest, self.cx.edge(edges[1]).dest);
        self.jump_target(source_block, taken)?;
        self.jump_target(source_block, fallthrough)?;
        // The edges are in the generic branch's order.
        let probabilities = self
            .cx
            .operation(branch)
            .properties::<crate::mir::OperationProperties>()
            .and_then(|p| p.successor_probabilities.clone());
        let mut jcc = MachineBuilder::new(JCC_1, block).cond("cond", ccode).reg("eflags", eflags);
        if let Some(probabilities) = probabilities {
            jcc = jcc.probabilities(probabilities);
        }
        jcc.build(self.cx)?;
        Ok(Selected::Nothing)
    }

    pub(super) fn select_return(&mut self, ret: OperationId) -> Result<Selected> {
        let source_block = self.cx.operation(ret).block.expect("a placed return");
        let block = self.block(source_block);
        self.guard_return(source_block)?;
        MachineBuilder::new(RET64, block).build(self.cx)?;
        let edge = self.cx.add_successor(block, self.exit, &[]);
        let state_operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
        let source_edge = self.cx.block(source_block).outgoing()[0];
        let returned: Vec<_> = self.cx.edge(source_edge).operands()[1..]
            .iter()
            .map(|&o| matchers::operand_value(self.cx, o))
            .collect();
        if returned.len() != self.return_values.len() {
            return Err("returned values do not match the calling convention".into());
        }
        for value in returned {
            if self.is_selected(value) {
                self.cx.add_operand(OperandOwner::Edge(edge), Some(value));
            } else {
                let operand = self.cx.add_operand(OperandOwner::Edge(edge), None);
                self.set_or_enqueue(operand, value);
            }
        }
        self.add_callee_save_return_operands(edge);
        self.set_or_enqueue_block_end(state_operand, source_block)?;
        let _ = add_mi_operand;
        Ok(Selected::Nothing)
    }

    /// The returns this slice does not select yet, by name: a tail call, a returned condition
    /// byte, an aggregate.
    fn guard_return(&mut self, source_block: crate::ir::BlockId) -> Result<()> {
        let edge = self.cx.block(source_block).outgoing()[0];
        for &operand in &self.cx.edge(edge).operands()[1..] {
            let value = matchers::operand_value(self.cx, operand);
            if !matches!(
                matchers::value_type(self.cx, value),
                LlvmType::Integer(_) | LlvmType::Pointer { .. } | LlvmType::Float | LlvmType::Double
            ) {
                return Err("returning this type is not selected yet".into());
            }
            if matchers::matches(
                self.cx,
                value,
                &[GenericOp::Zext, GenericOp::Sext, GenericOp::Icmp, GenericOp::Fcmp],
            ) {
                // A returned `i1`/`i8` comes from the comparison's `setcc` byte.
                return Err("returning a comparison result is not selected yet".into());
            }
        }
        Ok(())
    }
}
