//! Built-in bundle shape contracts checked on completed calls.
//! Preallocation frame relations also have incremental checked-edit gates.
use super::*;
use crate::llvm_ir::ValueName;

pub(super) fn arc_callback_name(name: Option<&ValueName>) -> bool {
    matches!(
        name.and_then(ValueName::as_bytes),
        Some(
            b"llvm.objc.retainAutoreleasedReturnValue"
                | b"llvm.objc.unsafeClaimAutoreleasedReturnValue"
                | b"objc_retainAutoreleasedReturnValue"
                | b"objc_unsafeClaimAutoreleasedReturnValue"
        )
    )
}

impl Module {
    /// Resolve the callback in a unique clang.arc.attachedcall bundle through
    /// constant constructor identities. None means the bundle is absent.
    /// Bad cardinality, a nonfunction or an unrecognized callback is InvalidCall;
    /// missing links are BrokenLink. Does not validate the consuming call's
    /// pointer-result/noreturn contract. This query never changes the graph.
    pub fn call_arc_attached_function(
        &self,
        id: InstructionId,
    ) -> Result<Option<FunctionId>, IrError> {
        let instruction = self.instruction(id)?;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let mut bundles = properties
            .operand_bundles
            .iter()
            .enumerate()
            .filter(|(_, bundle)| bundle.kind() == Some(OperandBundleKind::ClangArcAttachedCall));
        let Some((index, _)) = bundles.next() else {
            return Ok(None);
        };
        if bundles.next().is_some() {
            return Err(IrError::InvalidCall);
        }
        let inputs = instruction
            .bundle_inputs(index)
            .ok_or(IrError::InvalidCall)?;
        if inputs.len() != 1 {
            return Err(IrError::InvalidCall);
        }
        let value = self.operand(inputs[0])?.value.ok_or(IrError::BrokenLink)?;
        self.arc_attached_target(value, StorageContractView::default())?
            .map(Some)
            .ok_or(IrError::InvalidCall)
    }

    pub(super) fn arc_attached_target(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<Option<FunctionId>, IrError> {
        let root = self.strip_constant_identities(value)?;
        let ValueKind::Function(function) = self.value(root)?.kind else {
            return Ok(None);
        };
        Ok(arc_callback_name(view.name(self, root)?).then_some(function))
    }

    pub(super) fn verify_call_bundles(
        &self,
        instruction: InstructionRef<'_>,
    ) -> Result<(), IrError> {
        use OperandBundleKind as Kind;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let mut seen = HashSet::default();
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
                        || self.value(values[1])?.ty != TypeRef::I64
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
                    if self.value(values[0])?.ty != TypeRef::TOKEN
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
                    if token.ty != TypeRef::TOKEN {
                        return Err(IrError::InvalidCall);
                    }
                    if self.convergence_control(producer)?.is_none() {
                        return Err(IrError::InvalidCall);
                    }
                }
                Kind::ClangArcAttachedCall if values.len() == 1 => {
                    if self
                        .arc_attached_target(values[0], StorageContractView::default())?
                        .is_none()
                    {
                        return Err(IrError::InvalidCall);
                    }
                    if !matches!(
                        self.types[properties.return_type],
                        Type::Pointer { .. } | Type::TypedPointer { .. }
                    ) && (properties.return_type != TypeRef::VOID
                        || !self
                            .call_has_control_attribute(instruction, AttributeKind::NoReturn)?)
                    {
                        return Err(IrError::InvalidCall);
                    }
                }
                _ => return Err(IrError::InvalidCall),
            }
        }
        Ok(())
    }

    fn is_bundle_i32_constant(&self, value: ValueId) -> Result<bool, IrError> {
        let value = self.value(value)?;
        Ok(value.ty == TypeRef::I32
            && matches!(
                value.constant(),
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
