//! Split Itanium-style unwind predecessors while preserving existing SSA IDs.
use super::*;

/// One invoke unwind predecessor and its new landingpad/branch block.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct LandingPadSplit {
    pub source: BlockId,
    pub block: BlockId,
    pub landing_pad: InstructionId,
}

struct PadPlan {
    destination: BlockId,
    pad: InstructionId,
    edges: Vec<(BlockId, OperandId)>,
    labels: Vec<(OperandId, BlockId)>,
}

impl Module {
    /// Give every unwind predecessor of a landingpad its own pad/branch block.
    /// All predecessors must be invoke unwind edges. Catch/cleanup funclets and
    /// empty predecessor sets are rejected. Requires and produces verified IR.
    ///
    /// Copies the landingpad's clauses, cleanup flag and attachments. The old
    /// landingpad becomes a PHI of the copied exception values: its instruction,
    /// result, name and uses survive. Its old clause slots may be retired or
    /// repurposed. Every pre-existing PHI value/label slot survives; incoming
    /// labels now reference the corresponding new block. Other instructions and
    /// existing block order remain intact. New blocks are ordered by source
    /// function layout, immediately before the original destination.
    ///
    /// This preserves unwind dispatch and execution of the original body; it
    /// does not prove that caller-inserted code may execute on an unwind path.
    /// Rebuild all analyses after success. Every rejected edit restores layout,
    /// instruction/operand state, arena sizes, reverse uses and use-order hints.
    pub fn split_landingpad_predecessors(
        &mut self,
        destination: BlockId,
    ) -> Result<Vec<LandingPadSplit>, IrError> {
        self.verify()?;
        let plan = self.landingpad_split_plan(destination)?;
        self.landingpad_split_transaction(&plan, |module| {
            let splits = module.apply_landingpad_split(&plan)?;
            module.verify()?;
            Ok(splits)
        })
    }

    fn landingpad_split_plan(&self, destination: BlockId) -> Result<PadPlan, IrError> {
        let function = self.block(destination)?.parent;
        let pad = self.first_non_phi(destination)?;
        if self.instruction(pad)?.opcode != Opcode::LandingPad {
            return Err(IrError::InvalidEdgeSplit);
        }
        let mut edges = Vec::new();
        let mut predecessors = HashSet::default();
        for &source in self.function(function)?.blocks() {
            let successors = self.successors(source)?;
            if !successors.contains(&destination) {
                continue;
            }
            let terminator =
                self.instruction(*self.block(source)?.instructions().last().unwrap())?;
            if terminator.opcode != Opcode::Invoke
                || successors.get(1) != Some(&destination)
                || successors.first() == Some(&destination)
            {
                return Err(IrError::InvalidEdgeSplit);
            }
            let Some(InstructionOperands::Call(call)) = terminator.operand_roles() else {
                return Err(IrError::InvalidEdgeSplit);
            };
            edges.push((source, call.destinations[1]));
            predecessors.insert(source);
        }
        if edges.is_empty() {
            return Err(IrError::InvalidEdgeSplit);
        }
        let mut labels = Vec::new();
        for &id in self.block(destination)?.instructions() {
            let instruction = self.instruction(id)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            for pair in instruction.phi_incomings().ok_or(IrError::InvalidPhi)? {
                let label = self
                    .operand(pair.predecessor)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let ValueKind::Block(source) = self.value(label)?.kind else {
                    return Err(IrError::InvalidPhi);
                };
                if !predecessors.contains(&source) {
                    return Err(IrError::InvalidPhi);
                }
                labels.push((pair.predecessor, source));
            }
        }
        Ok(PadPlan {
            destination,
            pad,
            edges,
            labels,
        })
    }

    fn apply_landingpad_split(&mut self, plan: &PadPlan) -> Result<Vec<LandingPadSplit>, IrError> {
        let function = self.block(plan.destination)?.parent;
        let mut splits = Vec::new();
        let mut incoming = Vec::new();
        let mut blocks = HashMap::default();
        for &(source, _) in &plan.edges {
            let block = self.append_block(function, None)?;
            self.move_block_before(block, plan.destination)?;
            let landing_pad = self.clone_instruction_to_end(plan.pad, block, None, &[])?;
            self.append_instruction_with_operands(
                block,
                Opcode::Br,
                None,
                InstructionData::Plain,
                &[self.block(plan.destination)?.value],
            )?;
            incoming.extend([
                self.instruction(landing_pad)?.result.unwrap(),
                self.block(block)?.value,
            ]);
            blocks.insert(source, block);
            splits.push(LandingPadSplit {
                source,
                block,
                landing_pad,
            });
        }
        // Keep the original exception result and all users, including debug and
        // nested metadata references. Only dbg/annotation facts remain valid on
        // the PHI; copied pads retain the complete original attachment lists.
        self.replace_instruction_state(
            plan.pad,
            Opcode::Phi,
            InstructionData::Phi(FastMathFlags::default()),
            &incoming,
            true,
        )?;
        let mut replacements = Vec::new();
        for &(slot, source) in &plan.labels {
            replacements.push((slot, self.block(blocks[&source])?.value));
        }
        for &(source, slot) in &plan.edges {
            replacements.push((slot, self.block(blocks[&source])?.value));
        }
        self.set_operands(&replacements)?;
        Ok(splits)
    }

    // Only the edits above are covered: new anonymous blocks/pads/branches,
    // original pad state replacement and existing predecessor-label edits.
    fn landingpad_split_transaction<T>(
        &mut self,
        plan: &PadPlan,
        edit: impl FnOnce(&mut Self) -> Result<T, IrError>,
    ) -> Result<T, IrError> {
        let function = self.block(plan.destination)?.parent;
        let layout = self.function(function)?.blocks.clone();
        let pad = self.instruction(plan.pad)?;
        let pad_state = (
            pad.opcode,
            self.payloads.save(&pad.data),
            pad.operands.clone(),
            pad.metadata.clone(),
        );
        let mut touched: Vec<_> = plan
            .edges
            .iter()
            .map(|&(_, slot)| slot)
            .chain(plan.labels.iter().map(|&(slot, _)| slot))
            .chain(pad.operands.iter().copied())
            .collect();
        touched.sort_by_key(|slot| slot.slot());
        touched.dedup();
        let operands: Vec<_> = touched
            .into_iter()
            .map(|slot| (slot, self.operands[slot.slot()]))
            .collect();
        let mut values: HashSet<_> = operands
            .iter()
            .filter_map(|(_, o)| o.and_then(|o| o.value))
            .collect();
        values.insert(self.block(plan.destination)?.value);
        let uses: Vec<_> = values
            .into_iter()
            .map(|v| (v, self.values[v.slot()].uses.clone()))
            .collect();
        let payload_marks = self.payloads.marks();
        let counts = (
            self.blocks.len(),
            self.instructions.len(),
            self.values.len(),
            self.operands.len(),
        );
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = edit(self);
        if result.is_err() {
            self.functions[function.slot()].as_mut().unwrap().blocks = layout;
            let (opcode, data, pad_operands, metadata) = pad_state;
            let pad = self.instructions[plan.pad.slot()].as_mut().unwrap();
            self.payloads.restore(&mut pad.data, data);
            (pad.opcode, pad.operands, pad.metadata) = (opcode, pad_operands, metadata);
            for (slot, operand) in operands {
                self.operands[slot.slot()] = operand;
            }
            self.blocks.truncate(counts.0);
            self.instructions.truncate(counts.1);
            self.payloads.truncate(payload_marks);
            self.values.truncate(counts.2);
            self.operands.truncate(counts.3);
            for (value, uses) in uses {
                self.values[value.slot()].uses = uses;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn late_failure_restores_pad_slots_uses_allocations_and_active_hints() {
        let source = format!(
            "{}\nuselistorder_bb @f, %handler, {{1,0}}\n",
            include_str!("../../../tests/fixtures/landingpad_split.ll")
        );
        let mut module = crate::llvm_parse::parse_module(&source).unwrap();
        let destination = module
            .functions()
            .flat_map(|(_, f)| f.blocks().iter().copied())
            .find(|&b| {
                module.name(module.block(b).unwrap().value).unwrap() == Some(&b"handler"[..])
            })
            .unwrap();
        let plan = module.landingpad_split_plan(destination).unwrap();
        let before = format!("{module:?}");
        let counts = (
            module.blocks.len(),
            module.instructions.len(),
            module.values.len(),
            module.operands.len(),
        );
        let result: Result<(), IrError> = module.landingpad_split_transaction(&plan, |module| {
            module.apply_landingpad_split(&plan)?;
            module.verify()?;
            Err(IrError::InvalidEdgeSplit)
        });
        assert_eq!(result, Err(IrError::InvalidEdgeSplit));
        assert_eq!(format!("{module:?}"), before);
        assert_eq!(
            (
                module.blocks.len(),
                module.instructions.len(),
                module.values.len(),
                module.operands.len()
            ),
            counts
        );
        module.verify().unwrap();
        module.split_landingpad_predecessors(destination).unwrap();
        module.verify().unwrap();
    }
}
