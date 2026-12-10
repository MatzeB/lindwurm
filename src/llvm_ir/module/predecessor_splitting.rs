//! Group supported predecessor edges and merge their PHI inputs.
use super::*;
use crate::llvm_ir::ValueName;

struct PhiInputs {
    instruction: InstructionId,
    kept: Vec<(ValueId, BlockId)>,
    moved: Vec<(ValueId, BlockId)>,
}

impl Module {
    /// Query all successor slots from source to destination that can be grouped
    /// by split_predecessors. Supports branch/switch occurrences, invoke normal
    /// and callbr default edges. Unwind/indirect occurrences, unsupported source
    /// terminators and non-predecessors return InvalidEdgeSplit. A destination
    /// reached by both default and indirect edges is rejected as a whole.
    /// This read-only query checks edge kinds and scope; it does not verify the
    /// whole graph, destination PHIs or EH placement.
    pub fn predecessor_split_slots(
        &self,
        source: BlockId,
        destination: BlockId,
    ) -> Result<Vec<OperandId>, IrError> {
        let target = self.block(destination)?;
        let block = self.block(source)?;
        if block.parent != target.parent {
            return Err(IrError::CrossFunction);
        }
        let terminator = self.instruction(
            *block
                .instructions()
                .last()
                .ok_or(IrError::InvalidEdgeSplit)?,
        )?;
        let slots: Vec<_> = match terminator.operand_roles() {
            Some(InstructionOperands::Branch(branch)) => branch.destinations().collect(),
            Some(InstructionOperands::Switch(switch)) => switch.destinations().collect(),
            Some(InstructionOperands::Call(call))
                if matches!(terminator.opcode, Opcode::Invoke | Opcode::CallBr) =>
            {
                for &slot in call.destinations.iter().skip(1) {
                    if self.operand(slot)?.value == Some(target.value) {
                        return Err(IrError::InvalidEdgeSplit);
                    }
                }
                vec![*call.destinations.first().ok_or(IrError::InvalidEdgeSplit)?]
            }
            _ => return Err(IrError::InvalidEdgeSplit),
        };
        let mut matching = Vec::new();
        for slot in slots {
            if self.operand(slot)?.value == Some(target.value) {
                matching.push(slot);
            }
        }
        if matching.is_empty() {
            return Err(IrError::InvalidEdgeSplit);
        }
        Ok(matching)
    }

    /// Route every edge from the selected predecessors to `destination` through
    /// a new block immediately before it. Duplicate predecessors are harmless;
    /// an empty group or non-predecessor is rejected. Supports branch/switch,
    /// invoke normal and callbr default edges. Unwind/indirect occurrences and
    /// EH-pad destinations require specialized splitting and are rejected.
    ///
    /// Original PHIs retain their result IDs and metadata. Moved inputs with
    /// different values get an unnamed merge PHI; a common value is forwarded.
    /// Parallel edge occurrences survive in merge PHIs. Source operand slots,
    /// branch metadata and all original block identities/order remain intact;
    /// original PHI slots survive by position. Names remain debug names.
    ///
    /// Requires verified input and verifies the completed module. Handle, edge
    /// and PHI checks precede allocation. This preserves semantics; analyses
    /// must be rebuilt after the CFG edit.
    pub fn split_predecessors(
        &mut self,
        destination: BlockId,
        predecessors: &[BlockId],
        name: Option<ValueName>,
    ) -> Result<BlockId, IrError> {
        self.verify()?;
        let split = self.split_predecessors_unverified(destination, predecessors, name)?;
        self.verify()?;
        Ok(split)
    }

    /// [`split_predecessors`](Self::split_predecessors) without verifying the whole module before
    /// and after: for a pass that verifies between its steps by its own policy, where a
    /// verification per split makes a pass over a large module quadratic. The module must be
    /// valid on entry.
    pub fn split_predecessors_unverified(
        &mut self,
        destination: BlockId,
        predecessors: &[BlockId],
        name: Option<ValueName>,
    ) -> Result<BlockId, IrError> {
        let function = self.block(destination)?.parent;
        if predecessors.is_empty() {
            return Err(IrError::InvalidEdgeSplit);
        }
        let mut selected = HashSet::default();
        for &source in predecessors {
            if self.block(source)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            selected.insert(source);
        }
        let first = self.instruction(self.first_non_phi(destination)?)?;
        if matches!(
            first.opcode,
            Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad | Opcode::CatchSwitch
        ) {
            return Err(IrError::InvalidEdgeSplit);
        }
        let mut edges = Vec::new();
        // Function order, rather than hash-set iteration, gives stable use order.
        for &source in self.function(function)?.blocks() {
            if !selected.contains(&source) {
                continue;
            }
            edges.extend(self.predecessor_split_slots(source, destination)?);
        }
        let mut plans = Vec::new();
        for &id in self.block(destination)?.instructions() {
            let instruction = self.instruction(id)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            let mut plan = PhiInputs {
                instruction: id,
                kept: Vec::new(),
                moved: Vec::new(),
            };
            for input in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                let value = self
                    .operand(input.value)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let label = self
                    .operand(input.predecessor)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let ValueKind::Block(predecessor) = self.value(label)?.kind else {
                    return Err(IrError::InvalidPhi);
                };
                if selected.contains(&predecessor) {
                    plan.moved.push((value, predecessor));
                } else {
                    plan.kept.push((value, predecessor));
                }
            }
            if plan.moved.len() != edges.len() {
                return Err(IrError::InvalidPhi);
            }
            plans.push(plan);
        }
        let split = self.append_block(function, name)?;
        self.move_block_before(split, destination)?;
        for mut plan in plans {
            let common = plan.moved[0].0;
            let value = if plan.moved.iter().all(|&(value, _)| value == common) {
                common
            } else {
                let result = self.instruction(plan.instruction)?.result.unwrap();
                let mut inputs = Vec::new();
                for (value, predecessor) in plan.moved {
                    inputs.extend([value, self.block(predecessor)?.value]);
                }
                let merged_name = match self.name(result)? {
                    Some(name) if !name.is_empty() => [name, b".merge"].concat(),
                    _ => b"merge".to_vec(),
                };

                let merged = self.append_instruction_with_operands(
                    split,
                    Opcode::Phi,
                    Some((self.value(result)?.ty.clone(), Some(merged_name.into()))),
                    InstructionData::Phi(FastMathFlags::default()),
                    &inputs,
                )?;
                self.instruction(merged)?.result.unwrap()
            };
            plan.kept.push((value, split));
            self.set_phi_incomings(plan.instruction, &plan.kept)?;
        }
        self.append_instruction_with_operands(
            split,
            Opcode::Br,
            None,
            InstructionData::Plain,
            &[self.block(destination)?.value],
        )?;
        let label = self.block(split)?.value;
        self.set_operands(
            &edges
                .into_iter()
                .map(|slot| (slot, label))
                .collect::<Vec<_>>(),
        )?;
        Ok(split)
    }
}
