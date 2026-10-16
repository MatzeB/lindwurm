use super::{
    BlockId, Constant, InstructionData, InstructionForm, InstructionId, IrError, Module, Opcode,
    OperandId, Type, ValueKind,
};
use std::collections::{HashMap, HashSet};

struct PhiPlan {
    instruction: InstructionId,
    retained: Vec<OperandId>,
}

impl Module {
    /// Replace a branch or switch with an unconditional branch to one existing
    /// successor occurrence. The caller proves that selecting this edge is
    /// appropriate. PHIs are repaired, including parallel edges and self loops.
    /// PHIs losing every input are replaced with poison and erased; one-input
    /// PHIs remain. The terminator and retained operand handles stay stable.
    /// Dead condition producers and unreachable blocks remain for later passes.
    pub fn select_successor(
        &mut self,
        source: BlockId,
        successor_index: usize,
    ) -> Result<InstructionId, IrError> {
        let block = self.block(source)?;
        let function = block.parent;
        let source_value = block.value;
        let terminator = *block
            .instructions
            .last()
            .ok_or(IrError::InvalidEdgeSelection)?;
        for (index, &id) in block.instructions.iter().enumerate() {
            let instruction = self.instruction(id)?;
            if instruction.parent != source
                || instruction.opcode.is_terminator() != (index + 1 == block.instructions.len())
            {
                return Err(IrError::InvalidEdgeSelection);
            }
        }
        let instruction = self.instruction(terminator)?;
        let form = self.instruction_form(terminator)?;
        let edge = match form {
            InstructionForm::Branch if successor_index == 0 => instruction.operands[0],
            InstructionForm::ConditionalBranch if successor_index < 2 => {
                instruction.operands[successor_index + 1]
            }
            InstructionForm::Switch => *instruction
                .operands
                .iter()
                .skip(1)
                .step_by(2)
                .nth(successor_index)
                .ok_or(IrError::InvalidEdgeSelection)?,
            _ => return Err(IrError::InvalidEdgeSelection),
        };
        for &slot in &instruction.operands {
            self.check_operand_assignment(
                slot,
                self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
            )?;
        }
        if form == InstructionForm::Branch {
            return Ok(terminator);
        }
        let successors = self.successors(source)?;
        let target = *successors
            .get(successor_index)
            .ok_or(IrError::InvalidEdgeSelection)?;
        let occurrence = successors[..successor_index]
            .iter()
            .filter(|&&block| block == target)
            .count();
        let mut multiplicities = HashMap::new();
        for &successor in &successors {
            *multiplicities.entry(successor).or_insert(0usize) += 1;
        }
        let mut plans = Vec::new();
        let mut seen = HashSet::new();
        for destination in successors
            .iter()
            .copied()
            .filter(|block| seen.insert(*block))
        {
            if self.block(destination)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            let first = self.instruction(self.first_non_phi(destination)?)?;
            if matches!(
                first.opcode,
                Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch
            ) {
                return Err(IrError::InvalidEdgeSelection);
            }
            let mut expected = HashMap::new();
            for predecessor in self.predecessors(destination)? {
                *expected.entry(predecessor).or_insert(0usize) += 1;
            }
            let mut past_phis = false;
            for &id in self.block(destination)?.instructions() {
                let phi = self.instruction(id)?;
                if phi.opcode != Opcode::Phi {
                    past_phis = true;
                    continue;
                }
                if past_phis {
                    return Err(IrError::InvalidPhi);
                }
                self.instruction_form(id)?;
                let mut incoming = HashMap::new();
                let mut common_values = HashMap::new();
                let mut retained = Vec::new();
                let mut source_occurrence = 0;
                for pair in phi.operands.chunks_exact(2) {
                    let value = self.operand(pair[0])?.value.ok_or(IrError::BrokenLink)?;
                    let label = self.operand(pair[1])?.value.ok_or(IrError::BrokenLink)?;
                    self.check_operand_assignment(pair[0], value)?;
                    self.check_operand_assignment(pair[1], label)?;
                    let ValueKind::Block(predecessor) = self.value(label)?.kind else {
                        return Err(IrError::InvalidPhi);
                    };
                    if common_values
                        .insert(predecessor, value)
                        .is_some_and(|old| old != value)
                    {
                        return Err(IrError::InvalidPhi);
                    }
                    *incoming.entry(predecessor).or_insert(0usize) += 1;
                    if label != source_value {
                        retained.extend_from_slice(pair);
                    } else {
                        if destination == target && source_occurrence == occurrence {
                            retained.extend_from_slice(pair);
                        }
                        source_occurrence += 1;
                    }
                }
                if incoming != expected || source_occurrence != multiplicities[&destination] {
                    return Err(IrError::InvalidPhi);
                }
                if retained.is_empty() {
                    let result = phi.result.ok_or(IrError::InvalidPhi)?;
                    let ty = &self.value(result)?.ty;
                    self.validate_type(ty).map_err(|_| IrError::InvalidType)?;
                    let resolved = self.resolve_type(ty).map_err(|_| IrError::InvalidType)?;
                    if !resolved.is_first_class()
                        || matches!(resolved, Type::Label | Type::Metadata | Type::Token)
                        || !self.constant_fits_type(&Constant::Poison, ty)
                    {
                        return Err(IrError::InvalidPhi);
                    }
                    for &slot in self.value(result)?.uses() {
                        self.check_operand_assignment(slot, result)?;
                    }
                }
                plans.push(PhiPlan {
                    instruction: id,
                    retained,
                });
            }
        }
        // Only RAUW may still fail after preflight. Its operand transaction
        // restores links; remove any newly interned poison literals as well.
        let value_count = self.values.len();
        let replacement = (|| {
            let mut assignments = Vec::new();
            for plan in plans.iter().filter(|plan| plan.retained.is_empty()) {
                let result = self
                    .instruction(plan.instruction)?
                    .result
                    .ok_or(IrError::InvalidPhi)?;
                let poison =
                    self.add_constant_value(self.value(result)?.ty.clone(), Constant::Poison)?;
                assignments.extend(
                    self.value(result)?
                        .uses()
                        .iter()
                        .map(|&slot| (slot, poison)),
                );
            }
            self.set_operands(&assignments)
        })();
        if let Err(error) = replacement {
            self.literal_constants
                .retain(|_, value| value.slot < value_count);
            self.values.truncate(value_count);
            return Err(error);
        }
        self.discard_use_list_orders();
        let empty: Vec<_> = plans
            .iter()
            .filter(|plan| plan.retained.is_empty())
            .map(|plan| plan.instruction)
            .collect();
        self.erase_instructions(&empty)
            .expect("preflighted PHIs have no result users after RAUW");
        for plan in plans.into_iter().filter(|plan| !plan.retained.is_empty()) {
            let retained: HashSet<_> = plan.retained.iter().copied().collect();
            let old = std::mem::replace(
                &mut self.instructions[plan.instruction.slot]
                    .as_mut()
                    .unwrap()
                    .operands,
                plan.retained,
            );
            for slot in old.into_iter().filter(|slot| !retained.contains(slot)) {
                self.retire_cfg_operand(slot);
            }
            for (index, &slot) in self.instructions[plan.instruction.slot]
                .as_ref()
                .unwrap()
                .operands
                .iter()
                .enumerate()
            {
                self.operands[slot.slot].as_mut().unwrap().index = index;
            }
        }
        let instruction = self.instructions[terminator.slot].as_mut().unwrap();
        let old = std::mem::replace(&mut instruction.operands, vec![edge]);
        instruction.opcode = Opcode::Br;
        instruction.data = InstructionData::Plain;
        instruction.metadata.retain(|attachment| {
            matches!(
                attachment.kind.as_bytes(),
                b"dbg" | b"llvm.loop" | b"annotation"
            )
        });
        for slot in old.into_iter().filter(|&slot| slot != edge) {
            self.retire_cfg_operand(slot);
        }
        self.operands[edge.slot].as_mut().unwrap().index = 0;
        Ok(terminator)
    }

    fn retire_cfg_operand(&mut self, id: OperandId) {
        if let Some(value) = self.operands[id.slot]
            .take()
            .and_then(|operand| operand.value)
        {
            self.values[value.slot].uses.retain(|&slot| slot != id);
        }
    }
}
