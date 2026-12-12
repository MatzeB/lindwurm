//! Musttail contracts: caller/call-site ABI and the linked return sequence.
use super::*;

fn parameter_abi_attributes(attributes: &[Attribute]) -> Vec<&Attribute> {
    use AttributeKind::*;
    let aligned = attributes
        .iter()
        .any(|a| matches!(a.kind(), Some(ByVal | ByRef)));
    attributes
        .iter()
        .filter(|a| {
            matches!(
                a.kind(),
                Some(
                    StructRet
                        | ByVal
                        | InAlloca
                        | InReg
                        | StackAlignment
                        | SwiftSelf
                        | SwiftAsync
                        | SwiftError
                        | Preallocated
                        | ByRef
                )
            ) || aligned && a.kind() == Some(Alignment)
        })
        .collect()
}

impl Module {
    fn musttail_types_congruent(&self, left: &Type, right: &Type) -> Result<bool, IrError> {
        if self.bound_shape(left).map_err(|_| IrError::InvalidType)?
            == self.bound_shape(right).map_err(|_| IrError::InvalidType)?
        {
            return Ok(true);
        }
        let address_space = |ty: &Type| match ty {
            Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
                Some(*address_space)
            }
            _ => None,
        };
        let left = self.resolve_type(left).map_err(|_| IrError::InvalidType)?;
        let right = self.resolve_type(right).map_err(|_| IrError::InvalidType)?;
        Ok(matches!((address_space(left), address_space(right)),
            (Some(left), Some(right)) if left == right))
    }

    pub(super) fn verify_musttail_call(
        &self,
        instruction: InstructionRef<'_>,
    ) -> Result<(), IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        if properties.tail_kind != TailCallKind::MustTail {
            return Ok(());
        }
        let block = self.block(instruction.parent)?;
        let caller = self.function(block.parent)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        if matches!(self.value(callee)?.kind, ValueKind::InlineAsm(_)) {
            return Err(IrError::InvalidCall);
        }
        let (parameters, variadic) = match properties.function_type.map(|ty| &self.types[ty]) {
            Some(Type::Function {
                parameters,
                variadic,
                ..
            }) => (parameters.as_slice(), *variadic),
            _ => (properties.argument_types.as_slice(), false),
        };
        if caller.variadic != variadic
            || caller.calling_convention != properties.calling_convention
            || !self.musttail_types_congruent(
                &self.types[caller.return_type],
                &self.types[properties.return_type],
            )?
        {
            return Err(IrError::InvalidCall);
        }

        let OperandOwner::Instruction(id) = self.operand(operands.callee)?.owner else {
            return Err(IrError::BrokenLink);
        };
        let position = block
            .instructions()
            .iter()
            .position(|&candidate| candidate == id)
            .ok_or(IrError::BrokenLink)?;
        let mut next = block
            .instructions()
            .get(position + 1)
            .map(|&id| self.instruction(id))
            .transpose()?
            .ok_or(IrError::InvalidCall)?;
        let mut returned = instruction.result;
        if next.opcode == Opcode::BitCast {
            let source = *next.operands().first().ok_or(IrError::InvalidCall)?;
            if self.operand(source)?.value != returned || returned.is_none() {
                return Err(IrError::InvalidCall);
            }
            returned = next.result;
            next = block
                .instructions()
                .get(position + 2)
                .map(|&id| self.instruction(id))
                .transpose()?
                .ok_or(IrError::InvalidCall)?;
        }
        if next.opcode != Opcode::Ret {
            return Err(IrError::InvalidCall);
        }
        if let Some(&slot) = next.operands().first() {
            let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
            if Some(value) != returned
                && !matches!(
                    self.value(value)?.constant(),
                    Some(Constant::Undef | Constant::Poison)
                )
            {
                return Err(IrError::InvalidCall);
            }
        }

        // LLVM Function::isIntrinsic tests the reserved llvm. namespace, not
        // registration in the target-specific intrinsic table.
        let intrinsic = self.called_function_for_instruction(instruction)?.is_some()
            && self
                .value_name(callee)?
                .and_then(crate::llvm_ir::ValueName::as_bytes)
                .is_some_and(|name| name.starts_with(b"llvm."));
        let caller_parameters = self.function_parameter_types(block.parent)?;
        if matches!(properties.calling_convention.number(), 18 | 20) {
            if variadic {
                return Err(IrError::InvalidCall);
            }
            for attributes in caller
                .argument_attributes
                .iter()
                .chain(properties.argument_attributes.iter().take(parameters.len()))
            {
                if parameter_abi_attributes(attributes).iter().any(|a| {
                    matches!(
                        a.kind(),
                        Some(
                            AttributeKind::InAlloca
                                | AttributeKind::InReg
                                | AttributeKind::SwiftError
                                | AttributeKind::Preallocated
                                | AttributeKind::ByRef
                        )
                    )
                }) {
                    return Err(IrError::InvalidCall);
                }
            }
        } else {
            if !intrinsic {
                if caller_parameters.len() != parameters.len() {
                    return Err(IrError::InvalidCall);
                }
                for (left, right) in caller_parameters.iter().zip(parameters) {
                    if !self.musttail_types_congruent(left, &self.types[*right])? {
                        return Err(IrError::InvalidCall);
                    }
                }
            }
            for (index, attributes) in caller.argument_attributes.iter().enumerate() {
                let called = properties
                    .argument_attributes
                    .get(index)
                    .map_or(&[][..], Vec::as_slice);
                let left = parameter_abi_attributes(attributes);
                let right = parameter_abi_attributes(called);
                // Attribute lists are sets; source order carries no ABI meaning.
                if left.len() != right.len() || left.iter().any(|a| !right.contains(a)) {
                    return Err(IrError::InvalidCall);
                }
            }
        }
        Ok(())
    }
}
