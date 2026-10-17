//! Native !range contracts and checked use through mutable metadata/value links.
use super::super::IntegerRangeSet;
use super::*;

impl Module {
    fn range_result_bits(&self, instruction: &Instruction) -> Result<u32, IrError> {
        if !matches!(
            instruction.opcode,
            Opcode::Load | Opcode::Call | Opcode::Invoke
        ) {
            return Err(IrError::InvalidRangeMetadata);
        }
        let ty = &self
            .value(instruction.result.ok_or(IrError::InvalidRangeMetadata)?)?
            .ty;
        match ty {
            Type::Integer(bits) => Ok(*bits),
            Type::Vector { element, .. } => match **element {
                Type::Integer(bits) => Ok(bits),
                _ => Err(IrError::InvalidRangeMetadata),
            },
            _ => Err(IrError::InvalidRangeMetadata),
        }
    }

    fn read_range_metadata(
        &self,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        expected_bits: Option<u32>,
        allow_pending: bool,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<Option<IntegerRangeSet>, IrError> {
        let Some(data) = data else {
            return if allow_pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidRangeMetadata);
        };
        if operands.is_empty() || !operands.len().is_multiple_of(2) {
            return Err(IrError::InvalidRangeMetadata);
        }
        let mut bits = expected_bits;
        let mut pending = false;
        let mut bounds = vec![];
        for (index, field) in operands.iter().enumerate() {
            let MetadataValue::TypedValue {
                ty: Type::Integer(width),
                operand,
            } = field
            else {
                return Err(IrError::InvalidRangeMetadata);
            };
            if !(1..=Type::MAX_INTEGER_BITS).contains(width) {
                return Err(IrError::InvalidRangeMetadata);
            }
            if bits.is_some_and(|bits| bits != *width) {
                return Err(IrError::InvalidRangeMetadata);
            }
            bits = Some(*width);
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
            if self.value(value)?.ty != Type::Integer(*width)
                || self.value(value)?.kind != ValueKind::Constant
            {
                return Err(IrError::InvalidRangeMetadata);
            }
            match self.fold_integer_constant(value)? {
                IntegerConstantFold::Value(value) => bounds.push(value),
                _ => return Err(IrError::InvalidRangeMetadata),
            }
        }
        if pending {
            return Ok(None);
        }
        let intervals = bounds
            .chunks_exact(2)
            .map(|pair| (pair[0].clone(), pair[1].clone()))
            .collect();
        IntegerRangeSet::from_intervals(bits.unwrap(), intervals)
            .map(Some)
            .map_err(|_| IrError::InvalidRangeMetadata)
    }

    /// Decode a complete range tuple from native value links. Symbolic,
    /// poison/undef, empty/full, unordered, overlapping and contiguous intervals
    /// are invalid. Forward shells or unfilled inputs report BrokenLink.
    pub fn range_metadata(&self, node: MetadataId) -> Result<IntegerRangeSet, IrError> {
        self.read_range_metadata(
            node,
            self.metadata_node(node)?.data.as_ref(),
            None,
            false,
            None,
        )?
        .ok_or(IrError::BrokenLink)
    }

    /// Current load/call/invoke result range, with scalar width for vector results.
    /// None means no attachment. This does not infer range return attributes.
    pub fn instruction_range(&self, id: InstructionId) -> Result<Option<IntegerRangeSet>, IrError> {
        let instruction = self.instruction(id)?;
        let Some(attachment) = instruction
            .metadata()
            .iter()
            .find(|a| a.kind.as_bytes() == b"range")
        else {
            return Ok(None);
        };
        let bits = self.range_result_bits(instruction)?;
        self.read_range_metadata(
            attachment.node,
            self.metadata_node(attachment.node)?.data.as_ref(),
            Some(bits),
            false,
            None,
        )
    }

    /// Build an anonymous range tuple from validated native intervals. Bounds
    /// use ordinary shared integer constants and reciprocal metadata operand slots.
    pub fn add_range_metadata(&mut self, range: &IntegerRangeSet) -> Result<MetadataId, IrError> {
        let node = self.reserve_inline_metadata(false);
        let mut operands = vec![];
        let mut assignments = vec![];
        for bound in range.intervals().iter().flat_map(|(low, high)| [low, high]) {
            let ty = Type::Integer(range.bit_width());
            let value = self.add_integer_constant(ty.clone(), bound.clone())?;
            let operand = self.add_metadata_value_operand(node, operands.len())?;
            operands.push(MetadataValue::TypedValue { ty, operand });
            assignments.push((operand, value));
        }
        self.rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple { operands },
            &assignments,
        )?;
        Ok(node)
    }

    /// Replace just this instruction's range attachment, leaving shared old
    /// nodes alive. Equal ranges and removing an absent range are exact no-ops.
    /// Invalid opcode/result widths and other attachment errors precede allocation.
    pub fn set_instruction_range(
        &mut self,
        id: InstructionId,
        range: Option<&IntegerRangeSet>,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if let Some(range) = range {
            if self.range_result_bits(instruction)? != range.bit_width() {
                return Err(IrError::InvalidRangeMetadata);
            }
            if self.instruction_range(id).ok().flatten().as_ref() == Some(range) {
                return Ok(());
            }
        } else if !instruction
            .metadata()
            .iter()
            .any(|a| a.kind.as_bytes() == b"range")
        {
            return Ok(());
        }
        let function = self.block(instruction.parent)?.parent;
        let mut metadata = instruction.metadata().to_vec();
        let position = metadata.iter().position(|a| a.kind.as_bytes() == b"range");
        if metadata
            .iter()
            .filter(|a| a.kind.as_bytes() == b"range")
            .count()
            > 1
        {
            return Err(IrError::InvalidMetadata);
        }
        let others: Vec<_> = metadata
            .iter()
            .filter(|a| a.kind.as_bytes() != b"range")
            .cloned()
            .collect();
        self.check_instruction_metadata_for_function(function, &others)?;
        match range {
            Some(range) => {
                let node = self.add_range_metadata(range)?;
                if let Some(position) = position {
                    metadata[position].node = node;
                } else {
                    metadata.push(MetadataAttachment {
                        kind: "range".into(),
                        node,
                    });
                }
            }
            None => {
                metadata.remove(position.unwrap());
            }
        }
        self.set_instruction_metadata(id, metadata)
    }

    pub(super) fn check_instruction_range_attachments(
        &self,
        instruction: &Instruction,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        for attachment in metadata.iter().filter(|a| a.kind.as_bytes() == b"range") {
            let bits = self.range_result_bits(instruction)?;
            self.read_range_metadata(
                attachment.node,
                self.metadata_node(attachment.node)?.data.as_ref(),
                Some(bits),
                allow_pending,
                None,
            )?;
        }
        Ok(())
    }

    pub(super) fn check_range_metadata_data_users(
        &self,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        for instruction in self.instructions.iter().flatten() {
            if instruction
                .metadata()
                .iter()
                .any(|a| a.node == node && a.kind.as_bytes() == b"range")
            {
                let bits = self.range_result_bits(instruction)?;
                self.read_range_metadata(node, data, Some(bits), true, replacement)?;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reciprocal_but_invalid_range_graph_is_rejected_by_the_final_verifier() {
        let mut module = crate::llvm_parse::parse_module("define i8 @f(ptr %p) {\nentry:\n %x = load i8, ptr %p, !range !0\n ret i8 %x\n}\n!0 = !{i8 0, i8 9}\n").unwrap();
        let node = module.metadata_reference(0);
        let slots: Vec<_> = module
            .owner_operands(OperandOwner::Metadata(node))
            .unwrap()
            .collect();
        let low = module.operand(slots[0]).unwrap().value.unwrap();
        let high = module.operand(slots[1]).unwrap().value.unwrap();
        module.operands[slots[1].slot].as_mut().unwrap().value = Some(low);
        module.values[high.slot]
            .uses
            .retain(|&slot| slot != slots[1]);
        module.values[low.slot].uses.push(slots[1]);
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidRangeMetadata));
    }
}
