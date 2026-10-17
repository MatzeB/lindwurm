//! Native branch-weight queries and edits, including profile-aware branch swaps.
use super::*;

impl Module {
    fn check_profile_weight(&self, value: ValueId) -> Result<(), IrError> {
        let data = self.value(value)?;
        if !matches!(data.ty, Type::Integer(_)) || data.kind != ValueKind::Constant {
            return Err(IrError::InvalidBranchWeights);
        }
        match self.fold_integer_constant(value)? {
            IntegerConstantFold::Value(_) => Ok(()),
            _ => Err(IrError::InvalidBranchWeights),
        }
    }

    /// Decode a branch_weights tuple into ordered integer constant handles.
    /// Other named profile kinds return None. Wrong shapes/types error; pending
    /// nodes or inputs report BrokenLink. Integer widths and bit patterns are
    /// preserved, including weights wider than the usual i32 builder convention.
    pub fn branch_weights(&self, node: MetadataId) -> Result<Option<Vec<ValueId>>, IrError> {
        let data = self
            .metadata_node(node)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidBranchWeights);
        };
        let Some(MetadataValue::String(kind)) = operands.first() else {
            return Err(IrError::InvalidBranchWeights);
        };
        if kind != b"branch_weights" {
            return Ok(None);
        }
        if operands.len() < 2 {
            return Err(IrError::InvalidBranchWeights);
        }
        let mut weights = vec![];
        for (index, field) in operands.iter().enumerate().skip(1) {
            let MetadataValue::TypedValue {
                ty: Type::Integer(bits),
                operand,
            } = field
            else {
                return Err(IrError::InvalidBranchWeights);
            };
            let slot = self.operand(*operand)?;
            if slot.owner != OperandOwner::Metadata(node) || slot.index != index {
                return Err(IrError::BrokenLink);
            }
            let value = slot.value.ok_or(IrError::BrokenLink)?;
            if self.value(value)?.ty != Type::Integer(*bits) {
                return Err(IrError::InvalidBranchWeights);
            }
            self.check_profile_weight(value)?;
            weights.push(value);
        }
        Ok(Some(weights))
    }

    fn check_branch_weight_count(
        &self,
        instruction: &Instruction,
        count: usize,
    ) -> Result<(), IrError> {
        let expected = match instruction
            .operand_roles()
            .ok_or(IrError::InvalidBranchWeights)?
        {
            InstructionOperands::Branch(branch) => branch.destinations().count(),
            InstructionOperands::Switch(switch) => switch.destinations().count(),
            InstructionOperands::IndirectBranch { destinations, .. } => destinations.len(),
            InstructionOperands::Select { .. } => 2,
            InstructionOperands::Call(call) => match instruction.opcode {
                Opcode::Call => 1,
                Opcode::Invoke if count == 1 || count == 2 => return Ok(()),
                Opcode::CallBr => call.destinations.len(),
                _ => return Err(IrError::InvalidBranchWeights),
            },
            _ => return Err(IrError::InvalidBranchWeights),
        };
        if count != expected || count == 0 {
            return Err(IrError::InvalidBranchWeights);
        }
        Ok(())
    }

    /// This instruction's ordered weights, validating opcode/count conventions.
    /// Absent !prof and other named profile families return None. This is an
    /// explicit query; the default verifier's profile-schema coverage is unchanged.
    pub fn instruction_branch_weights(
        &self,
        id: InstructionId,
    ) -> Result<Option<Vec<ValueId>>, IrError> {
        let instruction = self.instruction(id)?;
        let mut profiles = instruction
            .metadata()
            .iter()
            .filter(|a| a.kind.as_bytes() == b"prof");
        let Some(profile) = profiles.next() else {
            return Ok(None);
        };
        if profiles.next().is_some() {
            return Err(IrError::InvalidMetadata);
        }
        let weights = self.branch_weights(profile.node)?;
        if let Some(weights) = &weights {
            self.check_branch_weight_count(instruction, weights.len())?;
        }
        Ok(weights)
    }

    // Only fresh metadata nodes/operand slots are allocated. Inputs are existing
    // constants, so restoring their use lists also removes every fresh edge.
    fn with_weight_allocation<T>(
        &mut self,
        weights: &[ValueId],
        edit: impl FnOnce(&mut Self) -> Result<T, IrError>,
    ) -> Result<T, IrError> {
        let mut uses = HashMap::new();
        for &value in weights {
            self.check_profile_weight(value)?;
            uses.entry(value)
                .or_insert_with(|| self.values[value.slot].uses.clone());
        }
        let counts = (self.metadata_nodes.len(), self.operands.len());
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = edit(self);
        if result.is_err() {
            self.metadata_nodes.truncate(counts.0);
            self.operands.truncate(counts.1);
            for (value, original) in uses {
                self.values[value.slot].uses = original;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }

    fn build_branch_weights(&mut self, weights: &[ValueId]) -> Result<MetadataId, IrError> {
        let node = self.reserve_inline_metadata(false);
        let mut fields = vec![MetadataValue::String(b"branch_weights".to_vec())];
        let mut assignments = vec![];
        for &value in weights {
            let ty = self.value(value)?.ty.clone();
            let operand = self.add_metadata_value_operand(node, fields.len())?;
            fields.push(MetadataValue::TypedValue { ty, operand });
            assignments.push((operand, value));
        }
        self.rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple { operands: fields },
            &assignments,
        )?;
        Ok(node)
    }

    /// Build an anonymous profile tuple from nonempty integer constant handles.
    /// Counts are unsigned bit patterns at each constant's width; no scaling,
    /// probability normalization, i32 narrowing or text conversion is applied.
    /// Inputs may repeat. Failures leave all native state unchanged.
    pub fn add_branch_weights_metadata(
        &mut self,
        weights: &[ValueId],
    ) -> Result<MetadataId, IrError> {
        if weights.is_empty() {
            return Err(IrError::InvalidBranchWeights);
        }
        self.with_weight_allocation(weights, |module| module.build_branch_weights(weights))
    }

    /// Set this instruction's weights, replacing any existing !prof family.
    /// None removes branch_weights only, retaining other profile families.
    /// Equal handle lists and absent removals are exact no-ops. Changed weights
    /// get a fresh tuple, preserving old shared consumers and unrelated metadata.
    /// Opcode/count, input and remaining attachment checks precede allocation.
    pub fn set_instruction_branch_weights(
        &mut self,
        id: InstructionId,
        weights: Option<&[ValueId]>,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let old = self.instruction_branch_weights(id);
        if let Some(weights) = weights {
            self.check_branch_weight_count(instruction, weights.len())?;
            for &weight in weights {
                self.check_profile_weight(weight)?;
            }
            if old.as_ref().ok().and_then(|old| old.as_deref()) == Some(weights) {
                return Ok(());
            }
        } else {
            let known = if let Some(profile) = instruction
                .metadata()
                .iter()
                .find(|a| a.kind.as_bytes() == b"prof")
            {
                match &self.metadata_node(profile.node)?.data {
                    Some(MetadataNodeData::Tuple { operands }) => matches!(operands.first(),
                        Some(MetadataValue::String(kind)) if kind == b"branch_weights"),
                    _ => false,
                }
            } else {
                false
            };
            if !known {
                // Unknown named families stay intact. Malformed/pending roots
                // that cannot be classified still report the query's error.
                old?;
                return Ok(());
            }
        }
        let function = self.block(instruction.parent)?.parent;
        let mut metadata = instruction.metadata.clone();
        let position = metadata.iter().position(|a| a.kind.as_bytes() == b"prof");
        if metadata
            .iter()
            .filter(|a| a.kind.as_bytes() == b"prof")
            .count()
            > 1
        {
            return Err(IrError::InvalidMetadata);
        }
        let others: Vec<_> = metadata
            .iter()
            .filter(|a| a.kind.as_bytes() != b"prof")
            .cloned()
            .collect();
        self.check_instruction_metadata_for_function(function, &others)?;
        self.check_instruction_metadata_contracts(instruction, &others, true)?;
        match weights {
            Some(weights) => self.with_weight_allocation(weights, |module| {
                let node = module.build_branch_weights(weights)?;
                if let Some(index) = position {
                    metadata[index].node = node;
                } else {
                    metadata.push(MetadataAttachment {
                        kind: "prof".into(),
                        node,
                    });
                }
                module.set_instruction_metadata(id, metadata)
            }),
            None => {
                metadata.remove(position.unwrap());
                self.set_instruction_metadata(id, metadata)
            }
        }
    }

    /// Exchange a conditional branch's true/false destinations and weights.
    /// The condition is unchanged: callers decide when changing behavior is
    /// appropriate (or complement it separately). PHIs need no repair because
    /// predecessor multiplicities are unchanged, including parallel edges.
    /// Instruction/operand IDs and unrelated metadata survive; errors roll back
    /// all state. Shared profile tuples are never mutated. Non-branch profile
    /// families are preserved, and known malformed branch weights are rejected.
    pub fn swap_branch_successors(&mut self, id: InstructionId) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let Some(BranchOperands::Conditional {
            true_destination,
            false_destination,
            ..
        }) = instruction.branch_operands()
        else {
            return Err(IrError::InvalidEdgeSelection);
        };
        let left = self
            .operand(true_destination)?
            .value
            .ok_or(IrError::BrokenLink)?;
        let right = self
            .operand(false_destination)?
            .value
            .ok_or(IrError::BrokenLink)?;
        let weights = self.instruction_branch_weights(id)?;
        let reversed = weights.as_ref().map(|weights| vec![weights[1], weights[0]]);
        let changed_weights = reversed.as_ref() != weights.as_ref();
        let mut metadata = instruction.metadata.clone();
        let function = self.block(instruction.parent)?.parent;
        self.check_instruction_metadata_for_function(function, &metadata)?;
        self.check_instruction_metadata_contracts(instruction, &metadata, true)?;
        self.with_weight_allocation(reversed.as_deref().unwrap_or_default(), |module| {
            if changed_weights {
                let node = module.build_branch_weights(reversed.as_ref().unwrap())?;
                metadata
                    .iter_mut()
                    .find(|a| a.kind.as_bytes() == b"prof")
                    .unwrap()
                    .node = node;
            }
            // Last fallible operation; it restores slots/reverse uses on error.
            module.set_operands(&[(true_destination, right), (false_destination, left)])?;
            if changed_weights {
                module.instructions[id.slot].as_mut().unwrap().metadata = metadata;
                module.discard_use_list_orders();
            }
            Ok(())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_branch_operand_failure_restores_weight_nodes_slots_uses_and_hints() {
        let mut module = crate::llvm_parse::parse_module("define void @f(i1 %c) {\nentry:\n %not = xor i1 %c, true\n br i1 %c, label %a, label %b, !prof !0\na: ret void\nb: ret void\n uselistorder i1 %c, {1, 0}\n}\n!0 = !{!\"branch_weights\", i32 10, i64 90}\n").unwrap();
        let (_, function) = module.functions().next().unwrap();
        let hint = function.use_list_orders()[0];
        let branch = module.block(function.blocks()[0]).unwrap().instructions()[1];
        let slot = module.instruction(branch).unwrap().operands()[1];
        let mut foreign = Module::new();
        let f = foreign.add_function("foreign");
        let block = foreign.append_block(f, None).unwrap();
        let owner = foreign
            .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
        // Metadata preflight succeeds; operand assignment fails after the fresh
        // reversed tuple has installed its new reciprocal constant uses.
        module.operands[slot.slot].as_mut().unwrap().owner = OperandOwner::Instruction(owner);
        let before = format!("{module:?}");
        assert!(module.use_list_order_is_active(hint).unwrap());
        assert_eq!(
            module.swap_branch_successors(branch),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
