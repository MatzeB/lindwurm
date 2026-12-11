//! Structural setup/argument/teardown rules, independent of stack execution.
use super::*;
use crate::llvm_ir::ValueName;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum PreallocatedIntrinsic {
    Setup,
    Argument,
    Teardown,
}

impl PreallocatedIntrinsic {
    pub(super) fn from_name(name: Option<&ValueName>) -> Option<Self> {
        match name.and_then(ValueName::as_bytes) {
            Some(b"llvm.call.preallocated.setup") => Some(Self::Setup),
            Some(b"llvm.call.preallocated.arg") => Some(Self::Argument),
            Some(b"llvm.call.preallocated.teardown") => Some(Self::Teardown),
            _ => None,
        }
    }

    fn parameters(self) -> &'static [TypeRef] {
        match self {
            Self::Setup => &[TypeRef::I32],
            Self::Argument => &[TypeRef::TOKEN, TypeRef::I32],
            Self::Teardown => &[TypeRef::TOKEN],
        }
    }

    fn accepts_return(self, ty: &Type) -> bool {
        match self {
            Self::Setup => *ty == Type::Token,
            Self::Argument => matches!(
                ty,
                Type::Pointer { address_space: 0 }
                    | Type::TypedPointer {
                        address_space: 0,
                        ..
                    }
            ),
            Self::Teardown => *ty == Type::Void,
        }
    }
}

impl Module {
    pub(super) fn preallocated_call_kind(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
    ) -> Result<Option<PreallocatedIntrinsic>, IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(None);
        }
        let Some(&slot) = instruction.operands.first() else {
            return Err(IrError::InvalidCall);
        };
        let Some(target) = view.input(self, slot)? else {
            return Ok(None);
        };
        let Some(target) = self.constant_identity_if_ready(target)? else {
            return Ok(None);
        };
        if !matches!(self.value(target)?.kind, ValueKind::Function(_)) {
            return Ok(None);
        }
        Ok(PreallocatedIntrinsic::from_name(view.name(self, target)?))
    }

    pub(super) fn verify_preallocated_function(
        &self,
        function: FunctionId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let function = self.function(function)?;
        let Some(kind) = PreallocatedIntrinsic::from_name(view.name(self, function.value)?) else {
            return Ok(());
        };
        if !function.declaration
            || function.variadic
            || !kind.accepts_return(&self.types[function.return_type])
            || function.arguments.len() != kind.parameters().len()
        {
            return Err(IrError::InvalidPreallocated);
        }
        for (&argument, expected) in function.arguments.iter().zip(kind.parameters()) {
            if self.value(argument)?.ty != *expected {
                return Err(IrError::InvalidPreallocated);
            }
        }
        Ok(())
    }

    fn preallocated_input(
        &self,
        id: InstructionId,
        index: usize,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<Option<ValueId>, IrError> {
        let slot = *self
            .instruction(id)?
            .operands
            .get(index)
            .ok_or(IrError::InvalidCall)?;
        let value = view.input(self, slot)?;
        if value.is_none() && !allow_pending {
            return Err(IrError::BrokenLink);
        }
        Ok(value)
    }

    fn preallocated_literal_count(
        &self,
        id: InstructionId,
        index: usize,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<Option<IntegerValue>, IrError> {
        let Some(value) = self.preallocated_input(id, index, view, allow_pending)? else {
            return Ok(None);
        };
        let value = self.value(value)?;
        match &value.constant {
            Some(Constant::Integer(integer)) if value.ty == TypeRef::I32 => {
                Ok(Some(integer.clone()))
            }
            _ => Err(IrError::InvalidPreallocated),
        }
    }

    fn check_preallocated_schema(
        &self,
        id: InstructionId,
        kind: PreallocatedIntrinsic,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let properties = view.call(self, id)?.ok_or(IrError::InvalidCall)?;
        if self.instruction(id)?.opcode != Opcode::Call || !kind.accepts_return(&self.types[properties.return_type]) || properties.argument_types != kind.parameters()
            || properties.function_type.is_some_and(|ty| !matches!(&self.types[ty], Type::Function { result, parameters, variadic: false } if kind.accepts_return(&self.types[*result]) && parameters == kind.parameters()))
        {
            return Err(IrError::InvalidPreallocated);
        }
        let target = self
            .preallocated_input(id, 0, view, false)?
            .ok_or(IrError::BrokenLink)?;
        let target = self.strip_constant_identities(target)?;
        let ValueKind::Function(function) = self.value(target)?.kind else {
            return Err(IrError::InvalidPreallocated);
        };
        self.verify_preallocated_function(function, view)
    }

    pub(super) fn preallocated_setup_count(
        &self,
        token: ValueId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<Option<IntegerValue>, IrError> {
        let value = self.value(token)?;
        let ValueKind::Instruction(id) = value.kind else {
            return Err(IrError::InvalidPreallocated);
        };
        if value.ty != TypeRef::TOKEN || self.instruction(id)?.opcode != Opcode::Call {
            return Err(IrError::InvalidPreallocated);
        }
        let Some(callee) = self.preallocated_input(id, 0, view, allow_pending)? else {
            return Ok(None);
        };
        if allow_pending && self.constant_identity_if_ready(callee)?.is_none() {
            return Ok(None);
        }
        if self.preallocated_call_kind(id, view)? != Some(PreallocatedIntrinsic::Setup) {
            return Err(IrError::InvalidPreallocated);
        }
        if view.call(self, id)?.is_none() && allow_pending {
            return Ok(None);
        }
        self.check_preallocated_schema(id, PreallocatedIntrinsic::Setup, view)?;
        self.preallocated_literal_count(id, 1, view, allow_pending)
    }

    fn check_preallocated_local(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        use PreallocatedIntrinsic as Kind;
        let instruction = self.instruction(id)?;
        let kind = self.preallocated_call_kind(id, view)?;
        if instruction.opcode.is_call_like() {
            let Some(properties) = view.call(self, id)? else {
                return if allow_pending {
                    Ok(())
                } else {
                    Err(IrError::InvalidCall)
                };
            };
            let attributes = self.effective_attributes(
                &properties.attributes,
                &properties.attribute_groups,
                view.group,
            )?;
            let marked = attributes
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::Preallocated));
            let pending_groups = allow_pending
                && properties.attribute_groups.iter().any(|&group| {
                    view.group.is_none_or(|(changed, _)| changed != group)
                        && self.attribute_groups[group.slot()].attributes.is_none()
                });
            let callee_pending =
                allow_pending && self.preallocated_input(id, 0, view, true)?.is_none();
            if marked && kind != Some(Kind::Argument) && !callee_pending {
                return Err(IrError::InvalidPreallocated);
            }
            if let Some(kind) = kind {
                self.check_preallocated_schema(id, kind, view)?;
                match kind {
                    Kind::Setup => {
                        self.preallocated_literal_count(id, 1, view, allow_pending)?;
                    }
                    Kind::Argument => {
                        if !marked && !pending_groups {
                            return Err(IrError::InvalidPreallocated);
                        }
                        let index = self.preallocated_literal_count(id, 2, view, allow_pending)?;
                        if let Some(token) = self.preallocated_input(id, 1, view, allow_pending)? {
                            let count =
                                self.preallocated_setup_count(token, view, allow_pending)?;
                            if let (Some(index), Some(count)) = (index, count)
                                && (index.is_negative() || index >= count)
                            {
                                return Err(IrError::InvalidPreallocated);
                            }
                        }
                    }
                    Kind::Teardown => {
                        if let Some(token) = self.preallocated_input(id, 1, view, allow_pending)? {
                            self.preallocated_setup_count(token, view, allow_pending)?;
                        }
                    }
                }
            }
        }
        // Token uses in debug/metadata wrappers are not LLVM instruction users.
        // Ordinary IR uses require the designated arg/teardown input or bundle.
        for (index, &slot) in instruction.operands.iter().enumerate() {
            let Some(value) = view.input(self, slot)? else {
                continue;
            };
            if self.value(value)?.ty != TypeRef::TOKEN {
                continue;
            }
            let ValueKind::Instruction(producer) = self.value(value)?.kind else {
                continue;
            };
            if self.preallocated_call_kind(producer, view)? != Some(Kind::Setup) {
                continue;
            }
            if matches!(kind, Some(Kind::Argument | Kind::Teardown)) && index == 1 {
                continue;
            }
            if let Some(properties) = view.call(self, id)?
                && properties
                    .operand_bundles
                    .iter()
                    .enumerate()
                    .any(|(bundle_index, bundle)| {
                        bundle.kind() == Some(OperandBundleKind::Preallocated)
                            && bundle.input_types == [TypeRef::TOKEN]
                            && properties
                                .bundle_operand_range(bundle_index)
                                .is_some_and(|range| range.start == index)
                    })
            {
                continue;
            }
            return Err(IrError::InvalidPreallocated);
        }
        Ok(())
    }

    pub(super) fn check_preallocated_protocol(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        self.check_preallocated_local(id, view, allow_pending)?;
        if self.preallocated_call_kind(id, view)? == Some(PreallocatedIntrinsic::Setup)
            && let Some(token) = self.instruction(id)?.result
        {
            let mut checked = HashSet::default();
            for &slot in self.value(token)?.uses() {
                if view.input(self, slot)? != Some(token) {
                    continue;
                }
                match self.operand(slot)?.owner {
                    OperandOwner::Instruction(user) if checked.insert(user) => {
                        self.check_preallocated_local(user, view, allow_pending)?;
                    }
                    OperandOwner::Instruction(_)
                    | OperandOwner::Metadata(_)
                    | OperandOwner::MetadataAsValue(_)
                    | OperandOwner::DebugRecord(_) => {}
                    _ => return Err(IrError::InvalidPreallocated),
                }
            }
        }
        Ok(())
    }
}
