use super::{
    BlockId, Constant, InstructionData, InstructionForm, InstructionId, InstructionOperands,
    IrError, Module, Opcode, Operand, OperandId, OperandOwner, Type, ValueId, ValueKind,
};
use crate::hash::{HashMap, HashSet};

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
        let terminator = self.checked_cfg_terminator(source)?;
        let instruction = self.instruction(terminator)?;
        let form = self.instruction_form(terminator)?;
        let edge = if let Some(branch) = instruction.branch_operands() {
            branch.destinations().nth(successor_index)
        } else if let Some(switch) = instruction.switch_operands() {
            switch.destinations().nth(successor_index)
        } else {
            None
        }
        .ok_or(IrError::InvalidEdgeSelection)?;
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
        let plans = self.plan_phi_edge_retention(source, &successors, |destination, index| {
            destination == target && index == occurrence
        })?;
        self.apply_phi_edge_plans(plans)?;
        self.set_instruction_data(terminator, InstructionData::Plain)?;
        let instruction = self.instructions[terminator.slot()].as_mut().unwrap();
        let old = std::mem::replace(&mut instruction.operands, vec![edge]);
        instruction.opcode = Opcode::Br;
        instruction.metadata.retain(|attachment| {
            matches!(
                attachment.kind.as_bytes(),
                b"dbg" | b"llvm.loop" | b"annotation"
            )
        });
        for slot in old.into_iter().filter(|&slot| slot != edge) {
            self.retire_cfg_operand(slot);
        }
        self.operands[edge.slot()].as_mut().unwrap().index = 0;
        Ok(terminator)
    }

    /// Append a switch case and one incoming pair to every destination PHI.
    /// `incoming` must name every destination PHI exactly once. Parallel edges
    /// must carry identical values. Existing handles remain stable. Branch
    /// weights are dropped because no weight for the new edge was supplied.
    /// The caller is responsible for semantics and dominance of new inputs.
    /// Returns the zero-based case index (the default is not a case).
    pub fn append_switch_case(
        &mut self,
        switch: InstructionId,
        value: ValueId,
        destination: BlockId,
        incoming: &[(InstructionId, ValueId)],
    ) -> Result<usize, IrError> {
        let source = self.checked_switch_source(switch)?;
        let instruction = self.instruction(switch)?;
        let operands = instruction
            .switch_operands()
            .ok_or(IrError::InvalidSwitch)?;
        let condition = self.operand(operands.condition)?.value.unwrap();
        if self.value(value)?.ty != self.value(condition)?.ty {
            return Err(IrError::TypeMismatch);
        }
        let integer = self.switch_case_integer(value)?;
        for case in operands.cases() {
            if self.switch_case_integer(self.operand(case.value)?.value.unwrap())? == integer {
                return Err(IrError::InvalidSwitch);
            }
        }
        let case_index = operands.cases().len();
        let plans = self.plan_phi_edge_retention(source, &[destination], |_, _| true)?;
        let mut inputs = HashMap::default();
        for &(phi, value) in incoming {
            self.instruction(phi)?;
            self.value(value)?;
            if inputs.insert(phi, value).is_some() {
                return Err(IrError::InvalidPhi);
            }
        }
        if inputs.len() != plans.len() {
            return Err(IrError::InvalidPhi);
        }
        let function = self.block(source)?.parent;
        let label = self.block(source)?.value;
        for plan in &plans {
            let value = *inputs.get(&plan.instruction).ok_or(IrError::InvalidPhi)?;
            let phi = self.instruction(plan.instruction)?;
            let result = phi.result.ok_or(IrError::InvalidPhi)?;
            if self.value(value)?.ty != self.value(result)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if self
                .value_function(value)?
                .is_some_and(|owner| owner != function)
            {
                return Err(IrError::CrossFunction);
            }
            for input in phi.phi_incomings().ok_or(IrError::InvalidPhi)? {
                if self.operand(input.predecessor)?.value == Some(label)
                    && self.operand(input.value)?.value != Some(value)
                {
                    return Err(IrError::InvalidPhi);
                }
            }
        }
        // All validation precedes allocation or changes to links and metadata.
        self.discard_use_list_orders();
        for plan in plans {
            self.append_cfg_operand(plan.instruction, inputs[&plan.instruction]);
            self.append_cfg_operand(plan.instruction, label);
        }
        self.append_cfg_operand(switch, value);
        self.append_cfg_operand(switch, self.block(destination)?.value);
        self.drop_switch_weights(switch);
        Ok(case_index)
    }

    /// Remove one zero-based non-default case and repair its destination PHIs.
    /// Surviving cases retain their order and operand handles. Empty PHIs are
    /// replaced with poison and erased; single-input PHIs and a switch with no
    /// cases remain. Branch weights are dropped. The caller proves the edit
    /// appropriate and remains responsible for any resulting dominance repair.
    pub fn remove_switch_case(
        &mut self,
        switch: InstructionId,
        case_index: usize,
    ) -> Result<(), IrError> {
        let source = self.checked_switch_source(switch)?;
        let count = self.instruction(switch)?.operands.len() / 2 - 1;
        if case_index >= count {
            return Err(IrError::InvalidSwitch);
        }
        let successors = self.successors(source)?;
        let edge_index = case_index + 1;
        let destination = successors[edge_index];
        let occurrence = successors[..edge_index]
            .iter()
            .filter(|&&block| block == destination)
            .count();
        let plans =
            self.plan_phi_edge_retention(source, &[destination], |_, index| index != occurrence)?;
        self.apply_phi_edge_plans(plans)?;
        let start = 2 + case_index * 2;
        let removed: Vec<_> = self.instructions[switch.slot()]
            .as_mut()
            .unwrap()
            .operands
            .drain(start..start + 2)
            .collect();
        for slot in removed {
            self.retire_cfg_operand(slot);
        }
        for (index, &slot) in self.instructions[switch.slot()]
            .as_ref()
            .unwrap()
            .operands
            .iter()
            .enumerate()
        {
            self.operands[slot.slot()].as_mut().unwrap().index = index;
        }
        self.drop_switch_weights(switch);
        Ok(())
    }

    /// Redirect one successor occurrence and repair PHIs in both destinations.
    /// Incoming values must name every PHI in the new destination exactly once.
    /// Parallel edges from the same source must carry the same values after
    /// empty old-destination PHIs have been replaced with poison.
    ///
    /// Supports branches, switches, indirectbr, invoke's normal edge, and
    /// callbr's default edge. CFG/PHI/result handles and the redirected slot stay
    /// stable; PHIs losing every input are replaced with poison and erased.
    /// Other values' dominance and semantic equivalence are the caller's job.
    /// An unchanged destination needs no inputs, or a matching complete list;
    /// such no-ops preserve metadata and use-list directives.
    pub fn redirect_successor(
        &mut self,
        source: BlockId,
        successor_index: usize,
        destination: BlockId,
        incoming: &[(InstructionId, ValueId)],
    ) -> Result<OperandId, IrError> {
        let terminator = self.checked_cfg_terminator(source)?;
        let instruction = self.instruction(terminator)?;
        let edge = match instruction.operand_roles() {
            Some(InstructionOperands::Branch(branch)) => branch.destinations().nth(successor_index),
            Some(InstructionOperands::Switch(switch)) => switch.destinations().nth(successor_index),
            Some(InstructionOperands::IndirectBranch { destinations, .. }) => {
                destinations.get(successor_index).copied()
            }
            Some(InstructionOperands::Call(call))
                if matches!(instruction.opcode, Opcode::Invoke | Opcode::CallBr)
                    && successor_index == 0 =>
            {
                call.destinations.first().copied()
            }
            _ => None,
        }
        .ok_or(IrError::InvalidEdgeSelection)?;
        let function = self.block(source)?.parent;
        let target = self.block(destination)?;
        if target.parent != function {
            return Err(IrError::CrossFunction);
        }
        let label = target.value;
        let successors = self.successors(source)?;
        let old_destination = successors[successor_index];
        if destination == old_destination && incoming.is_empty() {
            return Ok(edge);
        }
        if destination != old_destination
            && self.function(function)?.blocks().first() == Some(&destination)
        {
            return Err(IrError::InvalidEdgeSelection);
        }
        self.check_operand_assignment(edge, label)?;
        let occurrence = successors[..successor_index]
            .iter()
            .filter(|&&block| block == old_destination)
            .count();
        let removed = if destination == old_destination {
            Vec::new()
        } else {
            self.plan_phi_edge_retention(source, &[old_destination], |_, index| {
                index != occurrence
            })?
        };
        let added = self.plan_phi_edge_retention(source, &[destination], |_, _| true)?;
        let erased: HashSet<_> = removed
            .iter()
            .filter(|plan| plan.retained.is_empty())
            .map(|plan| self.instruction(plan.instruction).unwrap().result.unwrap())
            .collect();
        let mut inputs = HashMap::default();
        for &(phi, value) in incoming {
            self.instruction(phi)?;
            self.value(value)?;
            if inputs.insert(phi, value).is_some() {
                return Err(IrError::InvalidPhi);
            }
        }
        if inputs.len() != added.len() {
            return Err(IrError::InvalidPhi);
        }
        let source_label = self.block(source)?.value;
        for plan in &added {
            let value = *inputs.get(&plan.instruction).ok_or(IrError::InvalidPhi)?;
            let phi = self.instruction(plan.instruction)?;
            if self.value(value)?.ty != self.value(phi.result.ok_or(IrError::InvalidPhi)?)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if self
                .value_function(value)?
                .is_some_and(|owner| owner != function)
            {
                return Err(IrError::CrossFunction);
            }
            for input in phi.phi_incomings().ok_or(IrError::InvalidPhi)? {
                if self.operand(input.predecessor)?.value == Some(source_label) {
                    let existing = self
                        .operand(input.value)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    if existing != value
                        && !(self.redirected_value_becomes_poison(existing, &erased)?
                            && self.redirected_value_becomes_poison(value, &erased)?)
                    {
                        return Err(IrError::InvalidPhi);
                    }
                }
            }
        }
        if destination == old_destination {
            return Ok(edge);
        }
        // All checks precede edits. This shared helper transactionally replaces
        // empty PHIs, returning the mapping needed for new incoming references.
        let replacements = self.apply_phi_edge_plans(removed)?;
        for plan in added {
            let value = inputs[&plan.instruction];
            self.append_cfg_operand(
                plan.instruction,
                replacements.get(&value).copied().unwrap_or(value),
            );
            self.append_cfg_operand(plan.instruction, source_label);
        }
        self.set_operand(edge, label)
            .expect("preflighted successor assignment");
        self.drop_switch_weights(terminator);
        Ok(edge)
    }

    fn redirected_value_becomes_poison(
        &self,
        value: ValueId,
        erased: &HashSet<ValueId>,
    ) -> Result<bool, IrError> {
        Ok(
            erased.contains(&value)
                || matches!(self.value(value)?.constant, Some(Constant::Poison)),
        )
    }

    fn checked_switch_source(&self, switch: InstructionId) -> Result<BlockId, IrError> {
        let instruction = self.instruction(switch)?;
        if self.instruction_form(switch)? != InstructionForm::Switch {
            return Err(IrError::InvalidSwitch);
        }
        let source = instruction.parent;
        if self.checked_cfg_terminator(source)? != switch {
            return Err(IrError::InvalidEdgeSelection);
        }
        Ok(source)
    }

    fn checked_cfg_terminator(&self, source: BlockId) -> Result<InstructionId, IrError> {
        let block = self.block(source)?;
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
        for &slot in &self.instruction(terminator)?.operands {
            self.check_operand_assignment(
                slot,
                self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
            )?;
        }
        Ok(terminator)
    }

    fn append_cfg_operand(&mut self, instruction: InstructionId, value: ValueId) -> OperandId {
        let operands = &mut self.instructions[instruction.slot()]
            .as_mut()
            .unwrap()
            .operands;
        let slot = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Instruction(instruction),
            index: operands.len(),
            value: Some(value),
        }));
        operands.push(slot);
        self.values[value.slot()].uses.push(slot);
        slot
    }

    fn drop_switch_weights(&mut self, switch: InstructionId) {
        self.instructions[switch.slot()]
            .as_mut()
            .unwrap()
            .metadata
            .retain(|attachment| attachment.kind.as_bytes() != b"prof");
    }

    fn plan_phi_edge_retention(
        &self,
        source: BlockId,
        destinations: &[BlockId],
        keep: impl Fn(BlockId, usize) -> bool,
    ) -> Result<Vec<PhiPlan>, IrError> {
        let block = self.block(source)?;
        let function = block.parent;
        let source_value = block.value;
        let successors = self.successors(source)?;
        let mut multiplicities = HashMap::default();
        for &successor in &successors {
            *multiplicities.entry(successor).or_insert(0usize) += 1;
        }
        let mut plans = Vec::new();
        let mut seen = HashSet::default();
        for destination in destinations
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
            let mut expected = HashMap::default();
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
                let mut incoming = HashMap::default();
                let mut common_values = HashMap::default();
                let mut retained = Vec::new();
                let mut source_occurrence = 0;
                for input in phi.phi_incomings().ok_or(IrError::InvalidPhi)? {
                    let value = self
                        .operand(input.value)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    let label = self
                        .operand(input.predecessor)?
                        .value
                        .ok_or(IrError::BrokenLink)?;
                    self.check_operand_assignment(input.value, value)?;
                    self.check_operand_assignment(input.predecessor, label)?;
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
                        retained.extend([input.value, input.predecessor]);
                    } else {
                        if keep(destination, source_occurrence) {
                            retained.extend([input.value, input.predecessor]);
                        }
                        source_occurrence += 1;
                    }
                }
                if incoming != expected
                    || source_occurrence != multiplicities.get(&destination).copied().unwrap_or(0)
                {
                    return Err(IrError::InvalidPhi);
                }
                if retained.is_empty() {
                    let result = phi.result.ok_or(IrError::InvalidPhi)?;
                    let ty = self.value_type(result)?;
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
        Ok(plans)
    }

    fn apply_phi_edge_plans(
        &mut self,
        plans: Vec<PhiPlan>,
    ) -> Result<HashMap<ValueId, ValueId>, IrError> {
        // Only RAUW may still fail after preflight. Its operand transaction
        // restores links; remove any newly interned poison literals as well.
        let value_count = self.values.len();
        let replacement = (|| {
            let mut replacements = HashMap::default();
            let mut assignments = Vec::new();
            for plan in plans.iter().filter(|plan| plan.retained.is_empty()) {
                let result = self
                    .instruction(plan.instruction)?
                    .result
                    .ok_or(IrError::InvalidPhi)?;
                let poison =
                    self.add_constant_value(self.value_type(result)?.clone(), Constant::Poison)?;
                replacements.insert(result, poison);
                assignments.extend(
                    self.value(result)?
                        .uses()
                        .iter()
                        .map(|&slot| (slot, poison)),
                );
            }
            self.set_operands(&assignments)?;
            Ok(replacements)
        })();
        let replacements = match replacement {
            Ok(replacements) => replacements,
            Err(error) => {
                self.literal_constants
                    .retain(|_, value| value.slot() < value_count);
                self.values.truncate(value_count);
                return Err(error);
            }
        };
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
                &mut self.instructions[plan.instruction.slot()]
                    .as_mut()
                    .unwrap()
                    .operands,
                plan.retained,
            );
            for slot in old.into_iter().filter(|slot| !retained.contains(slot)) {
                self.retire_cfg_operand(slot);
            }
            for (index, &slot) in self.instructions[plan.instruction.slot()]
                .as_ref()
                .unwrap()
                .operands
                .iter()
                .enumerate()
            {
                self.operands[slot.slot()].as_mut().unwrap().index = index;
            }
        }
        Ok(replacements)
    }

    fn retire_cfg_operand(&mut self, id: OperandId) {
        if let Some(value) = self.operands[id.slot()]
            .take()
            .and_then(|operand| operand.value)
        {
            self.values[value.slot()].uses.retain(|&slot| slot != id);
        }
    }
}
