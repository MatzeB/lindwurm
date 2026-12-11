//! Contract a branch/switch-only connection without recreating surviving IR.
use super::*;

impl Module {
    /// Merge a block into its sole distinct predecessor, returning that
    /// predecessor, or None when the CFG is ineligible. Parallel branch/switch
    /// edges are allowed when every predecessor successor is this block.
    /// Self loops, address-taken blocks, convergence loop hearts, cyclic entry
    /// PHIs and special predecessor terminators (invoke/callbr/indirectbr/EH)
    /// are ineligible.
    ///
    /// Requires verified input. Entry PHIs are replaced by their incoming
    /// values, including metadata/debug uses, and then erased. The connecting
    /// terminator and merged block are erased. All other instruction/result/
    /// operand/debug-record identities, metadata and relative order survive;
    /// successor PHI labels are redirected to the predecessor. The predecessor
    /// keeps its name and position. Rebuild CFG/dominance/loop analyses afterward.
    ///
    /// Ineligible inputs and errors preserve all state. Checks and the atomic
    /// operand transaction precede infallible teardown; no handles are allocated.
    /// Real merges conservatively invalidate use-list hints.
    pub fn merge_block_into_predecessor(
        &mut self,
        block: BlockId,
    ) -> Result<Option<BlockId>, IrError> {
        let data = self.block(block)?;
        let function = data.parent;
        let label = data.value;
        let cfg = self.control_flow_graph(function)?;
        let predecessors = cfg.predecessors(block)?;
        let Some(&predecessor) = predecessors.first() else {
            return Ok(None);
        };
        if predecessor == block || predecessors.iter().any(|&id| id != predecessor) {
            return Ok(None);
        }
        let predecessor_data = self.block(predecessor)?;
        let predecessor_label = predecessor_data.value;
        let connecting = *predecessor_data.instructions().last().unwrap();
        if !matches!(
            self.instruction(connecting)?.opcode,
            Opcode::Br | Opcode::Switch
        ) || cfg.successors(predecessor)?.iter().any(|&id| id != block)
        {
            return Ok(None);
        }
        // A scan commonly visits many ineligible blocks. Avoid repeating
        // whole-module semantic verification until the local CFG can merge.
        self.verify()?;
        // A blockaddress must retain the identity of its target block. Other
        // label uses (PHI labels and local metadata wrappers) can be redirected.
        for slot in self.uses(label)? {
            if matches!(self.operand(slot)?.owner, OperandOwner::Constant(_)) {
                return Ok(None);
            }
        }
        // A convergence.loop defines a block-sensitive region heart. Moving
        // it behind the predecessor's convergent operations can invalidate
        // control-token nesting even though ordinary SSA dominance survives.
        for &id in self.block(block)?.instructions() {
            if self.convergence_control(id)? == Some(ConvergenceControlKind::Loop) {
                return Ok(None);
            }
        }

        let mut phis = vec![];
        let mut incoming = HashMap::default();
        for &id in self.block(block)?.instructions() {
            let instruction = self.instruction(id)?;
            if instruction.opcode != Opcode::Phi {
                break;
            }
            let first = instruction.phi_incomings().unwrap().next().unwrap();
            let value = self.operand(first.value)?.value.unwrap();
            incoming.insert(instruction.result.unwrap(), value);
            phis.push(id);
        }
        // Resolve chains simultaneously. A cycle cannot supply a concrete
        // incoming value, so decline before changing uses or allocating poison.
        let mut replacements = vec![(label, predecessor_label)];
        for &id in &phis {
            let old = self.instruction(id)?.result.unwrap();
            let mut new = old;
            let mut seen = HashSet::default();
            while let Some(&next) = incoming.get(&new) {
                if !seen.insert(new) {
                    return Ok(None);
                }
                new = next;
            }
            replacements.push((old, new));
        }
        let mut assignments = vec![];
        for &(old, new) in &replacements {
            for slot in self.uses(old)? {
                assignments.push((slot, new));
            }
        }
        // This is the last fallible operation. It checks categories/types,
        // metadata scopes and dependent users against the simultaneous links,
        // restoring the entire original operand state if validation fails.
        self.set_operands(&assignments)?;

        let mut erased = phis;
        erased.push(connecting);
        let erased_set: HashSet<_> = erased.iter().copied().collect();
        for id in erased {
            let operands = self.instruction_operands(id).to_vec();
            let instruction = self.instructions[id.slot()].take().unwrap();
            for slot in operands {
                let value = self.operands.get(slot.slot()).unwrap().value.unwrap();
                self.unlink_use(value, slot);
                self.operands.set(slot.slot(), None);
            }
            if let Some(result) = instruction.result {
                debug_assert!(self.values[result.slot()].uses.is_empty());
                self.values[result.slot()].kind = ValueKind::Erased;
                self.names.remove(&result);
            }
        }
        let mut moved = self.blocks[block.slot()].take().unwrap();
        moved.instructions.retain(|id| !erased_set.contains(id));
        moved
            .items
            .retain(|item| !matches!(item, BlockItem::Instruction(id) if erased_set.contains(id)));
        for &id in &moved.instructions {
            self.instructions[id.slot()].as_mut().unwrap().parent = predecessor;
        }
        for item in &moved.items {
            if let BlockItem::DebugRecord(id) = *item {
                self.debug_records[id.slot()].as_mut().unwrap().parent = predecessor;
            }
        }
        let retained = self.blocks[predecessor.slot()].as_mut().unwrap();
        retained.instructions.retain(|&id| id != connecting);
        retained
            .items
            .retain(|&item| item != BlockItem::Instruction(connecting));
        retained.instructions.extend(moved.instructions);
        retained.items.extend(moved.items);
        self.functions[function.slot()]
            .as_mut()
            .unwrap()
            .blocks
            .retain(|&id| id != block);
        debug_assert!(self.values[label.slot()].uses.is_empty());
        self.values[label.slot()].kind = ValueKind::Erased;
        self.names.remove(&label);
        self.discard_use_list_orders();
        debug_assert!(self.verify().is_ok());
        Ok(Some(predecessor))
    }
}
