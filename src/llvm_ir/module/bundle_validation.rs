//! Built-in bundle contracts checked on completed modules, like immarg/musttail.
use super::*;

impl Module {
    pub(super) fn verify_call_bundles(&self, instruction: &Instruction) -> Result<(), IrError> {
        use OperandBundleKind as Kind;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let mut seen = HashSet::new();
        for (index, bundle) in properties.operand_bundles.iter().enumerate() {
            let Some(kind) = bundle.kind() else { continue };
            if !seen.insert(kind) {
                return Err(IrError::InvalidCall);
            }
            let inputs = instruction
                .bundle_inputs(index)
                .ok_or(IrError::InvalidCall)?;
            let values = inputs
                .iter()
                .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
                .collect::<Result<Vec<_>, _>>()?;
            match kind {
                Kind::Deopt | Kind::GcTransition | Kind::GcLive => {}
                Kind::CfGuardTarget if values.len() == 1 => {}
                Kind::Funclet if values.len() == 1 => {
                    let ValueKind::Instruction(pad) = self.value(values[0])?.kind else {
                        return Err(IrError::InvalidCall);
                    };
                    if !matches!(
                        self.instruction(pad)?.opcode,
                        Opcode::CatchPad | Opcode::CleanupPad
                    ) {
                        return Err(IrError::InvalidCall);
                    }
                }
                Kind::PtrAuth if values.len() == 2 => {
                    if !self.is_bundle_i32_constant(values[0])?
                        || self.value(values[1])?.ty != Type::Integer(64)
                        || self.called_function_for_instruction(instruction)?.is_some()
                    {
                        return Err(IrError::InvalidCall);
                    }
                }
                Kind::Kcfi if values.len() == 1 => {
                    if !self.is_bundle_i32_constant(values[0])? {
                        return Err(IrError::InvalidCall);
                    }
                }
                Kind::Preallocated if values.len() == 1 => {
                    let ValueKind::Instruction(setup) = self.value(values[0])?.kind else {
                        return Err(IrError::InvalidCall);
                    };
                    let setup = self.instruction(setup)?;
                    let function = self.called_function_for_instruction(setup)?;
                    if self.value(values[0])?.ty != Type::Token
                        || setup.opcode != Opcode::Call
                        || !self
                            .function_has_bundle_name(function, b"llvm.call.preallocated.setup")?
                    {
                        return Err(IrError::InvalidCall);
                    }
                }
                Kind::ConvergenceControl if values.len() == 1 => {
                    let token = self.value(values[0])?;
                    let ValueKind::Instruction(producer) = token.kind else {
                        return Err(IrError::InvalidCall);
                    };
                    if token.ty != Type::Token {
                        return Err(IrError::InvalidCall);
                    }
                    let producer = self.instruction(producer)?;
                    let Some(function) = self.called_function_for_instruction(producer)? else {
                        return Err(IrError::InvalidCall);
                    };
                    let name = self
                        .value_name(self.function(function)?.value)?
                        .and_then(super::super::ValueName::as_bytes);
                    if !matches!(
                        name,
                        Some(
                            b"llvm.experimental.convergence.entry"
                                | b"llvm.experimental.convergence.anchor"
                                | b"llvm.experimental.convergence.loop"
                        )
                    ) {
                        return Err(IrError::InvalidCall);
                    }
                    // Convergence-region/nesting rules need a separate CFG
                    // analysis; these are the local bundle/token contracts.
                }
                Kind::ClangArcAttachedCall if values.len() == 1 => {
                    let ValueKind::Function(function) = self.value(values[0])?.kind else {
                        return Err(IrError::InvalidCall);
                    };
                    let name = self
                        .value_name(self.function(function)?.value)?
                        .and_then(super::super::ValueName::as_bytes);
                    if !matches!(
                        name,
                        Some(
                            b"llvm.objc.retainAutoreleasedReturnValue"
                                | b"llvm.objc.unsafeClaimAutoreleasedReturnValue"
                                | b"objc_retainAutoreleasedReturnValue"
                                | b"objc_unsafeClaimAutoreleasedReturnValue"
                        )
                    ) {
                        return Err(IrError::InvalidCall);
                    }
                    if !matches!(
                        properties.return_type,
                        Type::Pointer { .. } | Type::TypedPointer { .. }
                    ) {
                        let mut attributes = self.resolved_attributes(
                            &properties.attributes,
                            &properties.attribute_groups,
                        )?;
                        if let Some(callee) = self.called_function_for_instruction(instruction)? {
                            attributes.extend(self.function_attributes(callee)?);
                        }
                        if properties.return_type != Type::Void
                            || !attributes
                                .iter()
                                .any(|a| a.kind() == Some(AttributeKind::NoReturn))
                        {
                            return Err(IrError::InvalidCall);
                        }
                    }
                }
                _ => return Err(IrError::InvalidCall),
            }
        }
        Ok(())
    }

    fn is_bundle_i32_constant(&self, value: ValueId) -> Result<bool, IrError> {
        let value = self.value(value)?;
        Ok(value.ty == Type::Integer(32)
            && matches!(
                value.constant,
                Some(Constant::Integer(_) | Constant::ZeroInitializer)
            ))
    }

    fn function_has_bundle_name(
        &self,
        function: Option<FunctionId>,
        name: &[u8],
    ) -> Result<bool, IrError> {
        Ok(match function {
            Some(function) => {
                self.value_name(self.function(function)?.value)?
                    .and_then(super::super::ValueName::as_bytes)
                    == Some(name)
            }
            None => false,
        })
    }
}
