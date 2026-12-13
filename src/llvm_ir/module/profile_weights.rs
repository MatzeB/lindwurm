//! Native branch-weight queries and edits, including profile-aware branch swaps.
use super::*;

/// Ordered native integer weights and their optional llvm.expect provenance.
/// Absence of the marker does not imply measured profile data.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BranchWeightProfile {
    pub weights: Vec<ValueId>,
    pub expected: bool,
}

impl Module {
    fn check_profile_weight(&self, value: ValueId) -> Result<(), IrError> {
        let data = self.value(value)?;
        if !matches!(self.types[data.ty], Type::Integer(_)) || data.kind != ValueKind::Constant {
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
        Ok(self
            .branch_weight_profile(node)?
            .map(|profile| profile.weights))
    }

    /// Decode weights together with their optional expected-origin marker.
    pub fn branch_weight_profile(
        &self,
        node: MetadataId,
    ) -> Result<Option<BranchWeightProfile>, IrError> {
        self.read_branch_weight_profile_data(
            node,
            self.metadata_node(node)?.data.as_ref(),
            false,
            None,
        )
    }

    fn branch_weight_offset(fields: &[MetadataValue]) -> usize {
        if matches!(fields.get(1), Some(MetadataValue::String(kind)) if **kind == *b"expected") {
            2
        } else {
            1
        }
    }

    fn read_branch_weight_profile_data(
        &self,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<Option<BranchWeightProfile>, IrError> {
        let Some(data) = data else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidBranchWeights);
        };
        let Some(MetadataValue::String(kind)) = operands.first() else {
            return Err(IrError::InvalidBranchWeights);
        };
        if **kind != *b"branch_weights" {
            return Ok(None);
        }
        let offset = Self::branch_weight_offset(operands);
        if operands.len() <= offset {
            return Err(IrError::InvalidBranchWeights);
        }
        let mut weights = vec![];
        let mut pending = false;
        for (index, field) in operands.iter().enumerate().skip(offset) {
            let MetadataValue::TypedValue { ty, operand } = field else {
                return Err(IrError::InvalidBranchWeights);
            };
            let Type::Integer(bits) = &self.types[*ty] else {
                return Err(IrError::InvalidBranchWeights);
            };
            let slot = self.operand(*operand)?;
            if slot.owner != OperandOwner::Metadata(node) || slot.index != index {
                return Err(IrError::BrokenLink);
            }
            let value = if let Some((changed, value)) = replacement
                && changed == *operand
            {
                Some(value)
            } else {
                slot.value
            };
            let Some(value) = value else {
                if !allow_pending {
                    return Err(IrError::BrokenLink);
                }
                pending = true;
                continue;
            };
            if *self.value_type(value)? != Type::Integer(*bits) {
                return Err(IrError::InvalidBranchWeights);
            }
            self.check_profile_weight(value)?;
            weights.push(value);
        }
        Ok((!pending).then_some(BranchWeightProfile {
            weights,
            expected: offset == 2,
        }))
    }

    pub(super) fn check_profile_metadata_data(
        &self,
        instruction: InstructionRef<'_>,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        let Some(data) = data else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let MetadataNodeData::Tuple { operands } = data else {
            // Specialized debug nodes have LLVM operand layouts distinct from
            // their source fields. Do not invent a tuple layout for them. The
            // known operandless kinds cannot satisfy even the common prefix.
            return if Self::metadata_payload_has_no_operands(data) {
                Err(IrError::InvalidBranchWeights)
            } else {
                Ok(())
            };
        };
        let Some(MetadataValue::String(kind)) = operands.first() else {
            return Err(IrError::InvalidBranchWeights);
        };
        // LLVM's verifier wants a second operand on all but `!{!"unknown"}`, whose pass name
        // (`!{!"unknown", !"instcombine"}`) is newer; Python reads neither.
        if operands.len() < 2 && **kind != *b"unknown" {
            return Err(IrError::InvalidBranchWeights);
        }
        if **kind == *b"branch_weights" {
            self.check_branch_weight_count(
                instruction,
                operands.len() - Self::branch_weight_offset(operands),
            )?;
            self.read_branch_weight_profile_data(node, Some(data), allow_pending, replacement)?;
        }
        Ok(())
    }

    pub(super) fn check_instruction_profile_attachments(
        &self,
        instruction: InstructionRef<'_>,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        for attachment in metadata.iter().filter(|a| a.kind.as_bytes() == b"prof") {
            self.check_profile_metadata_data(
                instruction,
                attachment.node,
                self.metadata_node(attachment.node)?.data.as_ref(),
                allow_pending,
                None,
            )?;
        }
        Ok(())
    }

    fn check_branch_weight_count(
        &self,
        instruction: InstructionRef<'_>,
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
    /// complete query; checked edits and final verification enforce the same
    /// branch-weight schema, allowing pending metadata only during construction.
    pub fn instruction_branch_weights(
        &self,
        id: InstructionId,
    ) -> Result<Option<Vec<ValueId>>, IrError> {
        Ok(self
            .instruction_branch_weight_profile(id)?
            .map(|profile| profile.weights))
    }

    /// Completed profile snapshot, including llvm.expect provenance.
    pub fn instruction_branch_weight_profile(
        &self,
        id: InstructionId,
    ) -> Result<Option<BranchWeightProfile>, IrError> {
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
        let weights = self.branch_weight_profile(profile.node)?;
        if let Some(profile) = &weights {
            self.check_branch_weight_count(instruction, profile.weights.len())?;
        }
        Ok(weights)
    }

    // Only fresh metadata nodes/operand slots are allocated, so unlinking those slots restores
    // the use lists. Saving the lists first would copy the uses of the weights' constants in the
    // whole module for every instruction that gets a profile.
    fn with_weight_allocation<T>(
        &mut self,
        weights: &[ValueId],
        edit: impl FnOnce(&mut Self) -> Result<T, IrError>,
    ) -> Result<T, IrError> {
        for &value in weights {
            self.check_profile_weight(value)?;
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
            for slot in counts.1..self.operands.len() {
                if let Some(value) = self.operands.get(slot).and_then(|operand| operand.value) {
                    self.unlink_use(value, OperandId::new(self.id, slot));
                }
            }
            self.operands.truncate(counts.1);
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }

    fn build_branch_weights(
        &mut self,
        profile: &BranchWeightProfile,
    ) -> Result<MetadataId, IrError> {
        let node = self.reserve_inline_metadata(false);
        let mut fields = vec![MetadataValue::String(b"branch_weights".as_slice().into())];
        if profile.expected {
            fields.push(MetadataValue::String(b"expected".as_slice().into()));
        }
        let mut assignments = vec![];
        for &value in &profile.weights {
            let ty = self.value(value)?.ty;
            let operand = self.add_metadata_value_operand(node, fields.len())?;
            fields.push(MetadataValue::TypedValue { ty, operand });
            assignments.push((operand, value));
        }
        self.rewrite_fresh_metadata_data(
            node,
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
        self.add_branch_weight_profile(&BranchWeightProfile {
            weights: weights.to_vec(),
            expected: false,
        })
    }

    /// Build weights with explicit expected provenance, without source spelling.
    pub fn add_branch_weight_profile(
        &mut self,
        profile: &BranchWeightProfile,
    ) -> Result<MetadataId, IrError> {
        if profile.weights.is_empty() {
            return Err(IrError::InvalidBranchWeights);
        }
        self.with_weight_allocation(&profile.weights, |module| {
            module.build_branch_weights(profile)
        })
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
        let profile = weights.map(|weights| BranchWeightProfile {
            weights: weights.to_vec(),
            expected: self
                .instruction_branch_weight_profile(id)
                .ok()
                .flatten()
                .is_some_and(|old| old.expected),
        });
        self.set_instruction_branch_weight_profile(id, profile.as_ref())
    }

    /// Set weights and origin together. The weights-only setter preserves a
    /// completed existing origin, or uses no marker for a new/repaired profile.
    /// All no-op, sharing, repair and rollback guarantees apply to both setters.
    pub fn set_instruction_branch_weight_profile(
        &mut self,
        id: InstructionId,
        profile: Option<&BranchWeightProfile>,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        let old = self.instruction_branch_weight_profile(id);
        if let Some(profile) = profile {
            let weights = &profile.weights;
            self.check_branch_weight_count(instruction, weights.len())?;
            for &weight in weights {
                self.check_profile_weight(weight)?;
            }
            if old.as_ref().ok().and_then(|old| old.as_ref()) == Some(profile) {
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
                        Some(MetadataValue::String(kind)) if **kind == *b"branch_weights"),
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
        match profile {
            Some(profile) => self.with_weight_allocation(&profile.weights, |module| {
                let node = module.build_branch_weights(profile)?;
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
        let weights = self.instruction_branch_weight_profile(id)?;
        let reversed = weights.as_ref().map(|profile| BranchWeightProfile {
            weights: vec![profile.weights[1], profile.weights[0]],
            expected: profile.expected,
        });
        let changed_weights = reversed.as_ref() != weights.as_ref();
        let mut metadata = instruction.metadata.clone();
        let function = self.block(instruction.parent)?.parent;
        self.check_instruction_metadata_for_function(function, &metadata)?;
        self.check_instruction_metadata_contracts(instruction, &metadata, true)?;
        self.with_weight_allocation(
            reversed
                .as_ref()
                .map(|p| p.weights.as_slice())
                .unwrap_or_default(),
            |module| {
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
                    module.instructions[id.slot()].as_mut().unwrap().metadata = metadata;
                    module.discard_use_list_orders();
                }
                Ok(())
            },
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_failed_edit_takes_the_new_weights_out_of_the_use_lists() {
        let mut module = crate::llvm_parse::parse_module("define i32 @f(i32 %x) {\n %a = add i32 %x, 1\n %b = mul i32 %a, 1\n ret i32 %b\n}\n!0 = !{i32 1, i32 2}\n").unwrap();
        let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
        let before = module.state_text();
        let weights = [one, two, one];
        let result: Result<(), IrError> = module.with_weight_allocation(&weights, |module| {
            module.build_branch_weights(&BranchWeightProfile {
                weights: weights.to_vec(),
                expected: true,
            })?;
            assert_eq!(module.uses(one)?.count(), 5);
            Err(IrError::InvalidMetadata)
        });
        assert_eq!(result, Err(IrError::InvalidMetadata));
        assert_eq!(module.state_text(), before);
    }

    #[test]
    fn final_verification_rejects_bad_profile_prefixes_and_values_with_reciprocal_links() {
        for corrupt_header in [false, true] {
            let mut module = crate::llvm_parse::parse_module("define void @f(i1 %c) {\n br i1 %c, label %a, label %b, !prof !0\na: ret void\nb: ret void\n}\n!0 = !{!\"branch_weights\", i32 1, i32 2}\n").unwrap();
            let node = module.metadata_reference(0);
            if corrupt_header {
                let Some(MetadataNodeData::Tuple { operands }) =
                    &mut module.metadata_nodes[node.slot()].data
                else {
                    panic!()
                };
                operands[0] = MetadataValue::Null;
            } else {
                let slot = module
                    .owner_operands(OperandOwner::Metadata(node))
                    .unwrap()
                    .next()
                    .unwrap();
                let old = module.operand(slot).unwrap().value.unwrap();
                let poison = module
                    .add_constant_value(Type::Integer(32), Constant::Poison)
                    .unwrap();
                module.operands.set_value(slot.slot(), Some(poison));
                module.unlink_use(old, slot);
                module.link_use(poison, slot);
            }
            module.verify_links().unwrap();
            assert_eq!(module.verify(), Err(IrError::InvalidBranchWeights));
        }
    }

    #[test]
    fn unknown_profile_is_accepted_with_or_without_a_pass_name() {
        for node in ["!{!\"unknown\"}", "!{!\"unknown\", !\"instcombine\"}"] {
            let text = format!(
                "define i32 @f(i1 %c, i32 %x) {{\n %s = select i1 %c, i32 %x, i32 0, !prof !0\n br i1 %c, label %a, label %b, !prof !0\na: ret i32 %s\nb: ret i32 0\n}}\n!0 = {node}\n"
            );
            let module = crate::llvm_parse::parse_module(&text).unwrap();
            module.verify().unwrap();
            let (_, function) = module.functions().next().unwrap();
            let block = module.block(function.blocks()[0]).unwrap();
            for &instruction in block.instructions() {
                assert_eq!(module.instruction_branch_weights(instruction), Ok(None));
            }
        }
        // Other kinds still want a second operand.
        let text = "define void @f(i1 %c) {\n br i1 %c, label %a, label %b, !prof !0\na: ret void\nb: ret void\n}\n!0 = !{!\"branch_weights\"}\n";
        assert!(crate::llvm_parse::parse_module(text).is_err());
    }

    #[test]
    fn late_branch_operand_failure_restores_weight_nodes_slots_uses_and_hints() {
        let mut module = crate::llvm_parse::parse_module("define void @f(i1 %c) {\nentry:\n %not = xor i1 %c, true\n br i1 %c, label %a, label %b, !prof !0\na: ret void\nb: ret void\n uselistorder i1 %c, {1, 0}\n}\n!0 = !{!\"branch_weights\", i32 10, i64 90}\n").unwrap();
        let (_, function) = module.functions().next().unwrap();
        let hint = function.use_list_orders()[0];
        let branch = module.block(function.blocks()[0]).unwrap().instructions()[1];
        let slot = module.instruction(branch).unwrap().operands()[1];
        // An owner row past the end of the module's instructions: the operands keep their
        // owner's row only, so this is how a broken owner looks.
        let owner = InstructionId::new(module.id, module.instructions.len() + 100);
        // Metadata preflight succeeds; operand assignment fails after the fresh
        // reversed tuple has installed its new reciprocal constant uses.
        module
            .operands
            .set_owner(slot.slot(), OperandOwner::Instruction(owner));
        let before = format!("{module:?}");
        assert!(module.use_list_order_is_active(hint).unwrap());
        assert_eq!(
            module.swap_branch_successors(branch),
            Err(IrError::InvalidHandle)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
