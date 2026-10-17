//! Call argument constraints from call-site and direct-callee attributes.
use super::*;

impl Module {
    /// Whether an ordinary call argument has this attribute at the call site
    /// or on its direct function declaration. Bundle inputs and destinations
    /// are not arguments. Aliases and indirect callees contribute no attributes;
    /// no intrinsic-name inference is performed. Unlinked callees are errors.
    pub fn call_argument_has_attribute(
        &self,
        call: InstructionId,
        index: usize,
        kind: AttributeKind,
    ) -> Result<bool, IrError> {
        let instruction = self.instruction(call)?;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let attributes = properties
            .argument_attributes
            .get(index)
            .ok_or(IrError::InvalidHandle)?;
        let callee_slot = instruction
            .call_operands()
            .ok_or(IrError::InvalidCall)?
            .callee;
        let callee = self
            .operand(callee_slot)?
            .value
            .ok_or(IrError::BrokenLink)?;
        Ok(attributes
            .iter()
            .any(|attribute| attribute.kind() == Some(kind))
            || self.direct_callee_argument_has_attribute(callee, index, kind)?)
    }

    fn direct_callee_argument_has_attribute(
        &self,
        callee: ValueId,
        index: usize,
        kind: AttributeKind,
    ) -> Result<bool, IrError> {
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(false);
        };
        Ok(self
            .function(function)?
            .argument_attributes(index)
            .is_some_and(|attributes| {
                attributes
                    .iter()
                    .any(|attribute| attribute.kind() == Some(kind))
            }))
    }

    pub(super) fn verify_immediate_call_arguments(
        &self,
        instruction: &Instruction,
    ) -> Result<(), IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        for (index, &slot) in operands.arguments.iter().enumerate() {
            let inherited =
                self.direct_callee_argument_has_attribute(callee, index, AttributeKind::ImmArg)?;
            let explicit = properties.argument_attributes[index]
                .iter()
                .any(|attribute| attribute.kind() == Some(AttributeKind::ImmArg));
            // LLVM permits a redundant call-site immarg only when the direct
            // declaration has the same constraint.
            if explicit && !inherited {
                return Err(IrError::InvalidAttribute);
            }
            if inherited {
                let value = self.value(self.operand(slot)?.value.ok_or(IrError::BrokenLink)?)?;
                let immediate = matches!(
                    value.constant,
                    Some(Constant::Integer(_) | Constant::Bool(_) | Constant::Floating(_))
                ) || matches!(value.constant, Some(Constant::ZeroInitializer))
                    && (matches!(value.ty, Type::Integer(_) | Type::Byte(_))
                        || float_width(&value.ty).is_some());
                if !immediate {
                    return Err(IrError::InvalidCall);
                }
            }
        }
        Ok(())
    }
}
