//! Resolve a PHI value slot to one ordered CFG edge and split it natively.
use super::*;
use crate::llvm_ir::ValueName;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PhiIncomingEdge {
    pub source: BlockId,
    pub destination: BlockId,
    /// The occurrence in Module::successors(source), including parallel edges.
    pub successor_index: usize,
}

impl Module {
    /// Resolve a PHI's incoming value slot to the corresponding successor
    /// occurrence of its predecessor. Label slots and non-PHI owners return
    /// InvalidPhi. The value may be unfilled, but its predecessor and source
    /// CFG must resolve. Parallel occurrences use their order among incoming
    /// pairs for that predecessor, independently of other PHIs' pair order.
    pub fn phi_incoming_edge(&self, slot: OperandId) -> Result<PhiIncomingEdge, IrError> {
        let operand = self.operand(slot)?;
        let OperandOwner::Instruction(id) = operand.owner else {
            return Err(IrError::InvalidPhi);
        };
        let phi = self.instruction(id)?;
        if phi.opcode != Opcode::Phi || operand.index % 2 != 0 {
            return Err(IrError::InvalidPhi);
        }
        let source = self.operand_use_block(slot)?;
        let source_value = self.block(source)?.value;
        let occurrence = phi
            .phi_incomings()
            .ok_or(IrError::InvalidPhi)?
            .take(operand.index / 2)
            .filter(|pair| {
                self.operand(pair.predecessor)
                    .is_ok_and(|o| o.value == Some(source_value))
            })
            .count();
        let successor_index = self
            .successors(source)?
            .iter()
            .enumerate()
            .filter(|(_, b)| **b == phi.parent)
            .nth(occurrence)
            .map(|(index, _)| index)
            .ok_or(IrError::InvalidPhi)?;
        Ok(PhiIncomingEdge {
            source,
            destination: phi.parent,
            successor_index,
        })
    }

    /// Split the CFG occurrence feeding a specific PHI value slot. Original
    /// instructions, results and every PHI operand ID survive; the selected
    /// pair's label now names the inserted branch block. All other destination
    /// PHIs are repaired for that same successor occurrence.
    ///
    /// Requires verified input and verifies completed output. Supported edges:
    /// split_edge: branch/switch and invoke-normal/callbr-default. EH/unwind and
    /// indirect destinations return InvalidEdgeSplit. A rejected edit restores
    /// original layout, operands, reverse-use order, names and use-order hints.
    /// Analyses and expression snapshots must be rebuilt after success.
    pub fn split_phi_incoming_edge(
        &mut self,
        slot: OperandId,
        name: Option<ValueName>,
    ) -> Result<BlockId, IrError> {
        self.split_phi_incoming_edge_scope(slot, name, false)
    }

    /// As [`Module::split_phi_incoming_edge`] in a module that was valid before the function's
    /// body was edited: it verifies the function ([`Module::verify_function`]) instead of the
    /// whole module.
    pub fn split_phi_incoming_edge_and_verify_function(
        &mut self,
        slot: OperandId,
        name: Option<ValueName>,
    ) -> Result<BlockId, IrError> {
        self.split_phi_incoming_edge_scope(slot, name, true)
    }

    fn split_phi_incoming_edge_scope(
        &mut self,
        slot: OperandId,
        name: Option<ValueName>,
        local: bool,
    ) -> Result<BlockId, IrError> {
        let edge = self.phi_incoming_edge(slot)?;
        let scope = if local {
            Some(self.block(edge.source)?.parent)
        } else {
            None
        };
        self.verify_scope(scope)?;
        self.phi_edge_transaction(edge, |module| {
            let block = module.split_edge(edge.source, edge.successor_index, name)?;
            module.verify_scope(scope)?;
            Ok(block)
        })
    }

    // This rollback is specific to split_edge: it allocates one branch block
    // and changes existing CFG/PHI labels, without changing old instruction
    // properties or allocating constants/metadata. Do not use for other edits.
    fn phi_edge_transaction<T>(
        &mut self,
        edge: PhiIncomingEdge,
        edit: impl FnOnce(&mut Self) -> Result<T, IrError>,
    ) -> Result<T, IrError> {
        let function = self.block(edge.source)?.parent;
        let layout = self.function(function)?.blocks.clone();
        let names = self.names.clone();
        let source_value = self.block(edge.source)?.value;
        let destination_value = self.block(edge.destination)?.value;
        let uses = [source_value, destination_value]
            .into_iter()
            .map(|value| self.value(value).map(|data| (value, data.uses.clone())))
            .collect::<Result<Vec<_>, _>>()?;
        let terminator = *self
            .block(edge.source)?
            .instructions
            .last()
            .ok_or(IrError::BrokenLink)?;
        let mut slots = self.instruction(terminator)?.operands.clone();
        for &id in self.block(edge.destination)?.instructions() {
            let phi = self.instruction(id)?;
            if phi.opcode != Opcode::Phi {
                break;
            }
            slots.extend(
                phi.phi_incomings()
                    .ok_or(IrError::InvalidPhi)?
                    .map(|p| p.predecessor),
            );
        }
        let operands = slots
            .into_iter()
            .map(|slot| self.operand(slot).map(|o| (slot, o.value)))
            .collect::<Result<Vec<_>, _>>()?;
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
            for (slot, value) in operands {
                self.operands[slot.slot()].as_mut().unwrap().value = value;
            }
            self.functions[function.slot()].as_mut().unwrap().blocks = layout;
            self.blocks.truncate(counts.0);
            self.instructions.truncate(counts.1);
            self.payloads.truncate(payload_marks);
            self.values.truncate(counts.2);
            self.operands.truncate(counts.3);
            self.names = names;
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
    fn failed_completion_restores_the_existing_graph_and_allocation_state() {
        let mut module = crate::llvm_parse::parse_module(
            r#"define i32 @f(i1 %c, i32 %x) {
entry:
  br i1 %c, label %join, label %other, !dbg !0
other:
  br label %join
join:
  %p = phi i32 [%x, %entry], [0, %other]
  ret i32 %p
}
uselistorder_bb @f, %join, {1, 0}
!0 = !{!"location"}
"#,
        )
        .unwrap();
        let f = module.functions().next().unwrap().1;
        let join = f.blocks()[2];
        let phi = module.block(join).unwrap().instructions()[0];
        let slot = module.instruction(phi).unwrap().operands()[0];
        let edge = module.phi_incoming_edge(slot).unwrap();
        let before = format!("{module:?}");
        let counts = (
            module.blocks.len(),
            module.instructions.len(),
            module.values.len(),
            module.operands.len(),
        );
        let result: Result<(), IrError> = module.phi_edge_transaction(edge, |module| {
            module.split_edge(edge.source, edge.successor_index, Some("discarded".into()))?;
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
        module
            .split_phi_incoming_edge(slot, Some("discarded".into()))
            .unwrap();
        module.verify().unwrap();
    }
}
