//! Call argument constraints from call-site and direct-callee attributes.
use super::*;

impl Module {
    /// Value of the first ordinary argument marked returned at the call site,
    /// or otherwise on the directly called function with a matching prototype.
    /// Constant constructor identities are followed; aliases, remaining casts
    /// and signature mismatches contribute no attributes.
    /// Bundle inputs are excluded. A selected unfilled argument is BrokenLink;
    /// resolving inherited attributes also requires a filled callee.
    pub fn call_returned_argument(&self, call: InstructionId) -> Result<Option<ValueId>, IrError> {
        let instruction = self.instruction(call)?;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        for (index, attributes) in properties.argument_attributes.iter().enumerate() {
            if attributes
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::Returned))
            {
                let slot = *operands.arguments.get(index).ok_or(IrError::InvalidCall)?;
                return self
                    .operand(slot)?
                    .value
                    .ok_or(IrError::BrokenLink)
                    .map(Some);
            }
        }
        let callee = self.called_function_for_instruction(instruction)?;
        for (index, &slot) in operands.arguments.iter().enumerate() {
            if self.direct_callee_argument_has_attribute(callee, index, AttributeKind::Returned)? {
                return self
                    .operand(slot)?
                    .value
                    .ok_or(IrError::BrokenLink)
                    .map(Some);
            }
        }
        Ok(None)
    }

    /// The direct function only when its prototype equals the call-site
    /// prototype, following LLVM CallBase::getCalledFunction. Opaque-pointer
    /// calls may legally use a different signature; those, aliases, inline
    /// assembly and indirect calls return None. Constant constructor identities
    /// are followed without materialization. Unlinked callees are errors.
    pub fn called_function(&self, call: InstructionId) -> Result<Option<FunctionId>, IrError> {
        self.called_function_for_instruction(self.instruction(call)?)
    }

    pub(super) fn called_function_for_instruction(
        &self,
        instruction: InstructionRef<'_>,
    ) -> Result<Option<FunctionId>, IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        self.called_function_for_signature(properties, callee)
    }

    pub(super) fn called_function_for_signature(
        &self,
        properties: &CallProperties,
        callee: ValueId,
    ) -> Result<Option<FunctionId>, IrError> {
        let callee = self.strip_constant_identities(callee)?;
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(None);
        };
        let target = self.function(function)?;
        let (parameters, variadic) = match properties.function_type.map(|ty| &self.types[ty]) {
            Some(Type::Function {
                parameters,
                variadic,
                ..
            }) => (parameters.as_slice(), *variadic),
            _ => (properties.argument_types.as_slice(), false),
        };
        Ok((target.return_type == properties.return_type
            && target.variadic == variadic
            && self
                .function_parameter_refs(function)?
                .iter()
                .eq(parameters.iter()))
        .then_some(function))
    }

    /// Whether an ordinary call argument has this attribute at the call site
    /// or on its direct function declaration with a matching prototype. Bundle
    /// inputs and destinations are not arguments. Aliases and indirect callees
    /// contribute no attributes. Known intrinsic immediate constraints are
    /// installed as ordinary parameter attributes during construction/import. Operand bundles can weaken inherited readnone/readonly/writeonly
    /// promises, while explicit call-site promises survive. Unlinked callees
    /// are errors.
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
        let callee = self.called_function_for_instruction(instruction)?;
        if attributes
            .iter()
            .any(|attribute| attribute.kind() == Some(kind))
        {
            return Ok(true);
        }
        if !self.direct_callee_argument_has_attribute(callee, index, kind)? {
            return Ok(false);
        }
        if !matches!(
            kind,
            AttributeKind::ReadNone | AttributeKind::ReadOnly | AttributeKind::WriteOnly
        ) {
            return Ok(true);
        }
        let assume = match callee {
            Some(function) => {
                self.value_name(self.function(function)?.value)?
                    .and_then(crate::llvm_ir::ValueName::as_bytes)
                    == Some(b"llvm.assume".as_slice())
            }
            None => false,
        };
        let reading = !assume
            && properties.operand_bundles.iter().any(|bundle| {
                !matches!(
                    bundle.kind(),
                    Some(OperandBundleKind::PtrAuth | OperandBundleKind::Kcfi)
                )
            });
        let clobbering = !assume
            && properties.operand_bundles.iter().any(|bundle| {
                !matches!(
                    bundle.kind(),
                    Some(
                        OperandBundleKind::PtrAuth
                            | OperandBundleKind::Kcfi
                            | OperandBundleKind::Deopt
                            | OperandBundleKind::Funclet
                    )
                )
            });
        Ok(match kind {
            AttributeKind::ReadNone => !reading && !clobbering,
            AttributeKind::ReadOnly => !clobbering,
            AttributeKind::WriteOnly => !reading,
            _ => true,
        })
    }

    pub(super) fn direct_callee_argument_has_attribute(
        &self,
        callee: Option<FunctionId>,
        index: usize,
        kind: AttributeKind,
    ) -> Result<bool, IrError> {
        let Some(function) = callee else {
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
        instruction: InstructionRef<'_>,
    ) -> Result<(), IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let callee = self.called_function_for_instruction(instruction)?;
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
                    && (matches!(self.types[value.ty], Type::Integer(_) | Type::Byte(_))
                        || float_width(&self.types[value.ty]).is_some());
                if !immediate {
                    return Err(IrError::InvalidCall);
                }
            }
        }
        Ok(())
    }
}
