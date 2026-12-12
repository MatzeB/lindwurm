//! Reserved LLVM function symbols at published IR operand roots.
use super::bundle_validation::arc_callback_name as attached_name;
use super::*;
use crate::llvm_ir::{ScalarConstantFold, ValueName};

#[derive(Clone, Copy)]
pub(super) enum IntrinsicUseRole<'a> {
    Data,
    Metadata,
    Callee(Opcode, &'a CallProperties),
    AttachedCall,
    AnnotationCast,
}

pub(super) fn intrinsic_name(name: Option<&ValueName>) -> bool {
    name.and_then(ValueName::as_bytes)
        .is_some_and(|name| name.starts_with(b"llvm."))
}

fn annotation_name(name: Option<&ValueName>) -> bool {
    let Some(name) = name.and_then(ValueName::as_bytes) else {
        return false;
    };
    matches!(
        name,
        b"llvm.assume"
            | b"llvm.sideeffect"
            | b"llvm.pseudoprobe"
            | b"llvm.dbg.assign"
            | b"llvm.dbg.declare"
            | b"llvm.dbg.value"
            | b"llvm.dbg.label"
            | b"llvm.experimental.noalias.scope.decl"
    ) || [
        b"llvm.invariant.start".as_slice(),
        b"llvm.invariant.end",
        b"llvm.lifetime.start",
        b"llvm.lifetime.end",
        b"llvm.objectsize",
        b"llvm.ptr.annotation",
        b"llvm.var.annotation",
    ]
    .iter()
    .any(|stem| {
        name == *stem
            || name
                .strip_prefix(*stem)
                .is_some_and(|suffix| suffix.starts_with(b"."))
    })
}

/// The finite intrinsic families allowed as invoke callees by LLVM's verifier.
#[derive(Clone, Copy)]
enum InvokeIntrinsic {
    DoNothing,
    Seh,
    Coroutine,
    PatchPoint,
    StatePoint,
    WasmException,
}

impl InvokeIntrinsic {
    fn from_name(name: Option<&ValueName>) -> Option<Self> {
        match name.and_then(ValueName::as_bytes)? {
            b"llvm.donothing" => Some(Self::DoNothing),
            b"llvm.seh.try.begin"
            | b"llvm.seh.try.end"
            | b"llvm.seh.scope.begin"
            | b"llvm.seh.scope.end" => Some(Self::Seh),
            b"llvm.coro.resume"
            | b"llvm.coro.destroy"
            | b"llvm.coro.await.suspend.void"
            | b"llvm.coro.await.suspend.bool"
            | b"llvm.coro.await.suspend.handle" => Some(Self::Coroutine),
            b"llvm.experimental.patchpoint.void" | b"llvm.experimental.patchpoint.i64" => {
                Some(Self::PatchPoint)
            }
            b"llvm.experimental.gc.statepoint" => Some(Self::StatePoint),
            name if name.starts_with(b"llvm.experimental.gc.statepoint.") => Some(Self::StatePoint),
            b"llvm.wasm.throw" | b"llvm.wasm.rethrow" => Some(Self::WasmException),
            _ => None,
        }
    }
}

/// Shared by final verification, renaming and parameter-list preflight.
pub(super) fn check_immediate_parameter_attributes(
    name: Option<&ValueName>,
    attributes: &[Vec<Attribute>],
) -> Result<(), IrError> {
    if crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get) {
        return Ok(());
    }
    let Some(facts) = name
        .and_then(ValueName::as_str)
        .and_then(crate::llvm_ir::IntrinsicImmediateParameters::lookup)
    else {
        return Ok(());
    };
    for index in facts.indices() {
        if !attributes.get(index).is_some_and(|attrs| {
            attrs
                .iter()
                .any(|a| a.kind() == Some(AttributeKind::ImmArg))
        }) {
            return Err(IrError::InvalidAttribute);
        }
    }
    Ok(())
}

impl Module {
    /// Generated immediate-parameter facts for this function's intrinsic family.
    /// Other intrinsic attributes and full signatures are outside this query.
    pub fn intrinsic_immediate_parameters(
        &self,
        function: FunctionId,
    ) -> Result<Option<crate::llvm_ir::IntrinsicImmediateParameters>, IrError> {
        let value = self.function(function)?.value;
        Ok(self
            .name(value)?
            .and_then(|name| std::str::from_utf8(name).ok())
            .and_then(crate::llvm_ir::IntrinsicImmediateParameters::lookup))
    }

    pub(super) fn check_intrinsic_immediate_parameters(
        &self,
        function: FunctionId,
        name: Option<&ValueName>,
    ) -> Result<(), IrError> {
        check_immediate_parameter_attributes(name, &self.function(function)?.argument_attributes)
    }

    fn intrinsic_annotation_receiver(
        &self,
        id: InstructionId,
        properties: &CallProperties,
        view: StorageContractView<'_>,
    ) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode != Opcode::Call {
            return Ok(false);
        }
        let Some(target) = view.input(self, instruction.operands()[0])? else {
            return Ok(false);
        };
        let target = match self.intrinsic_use_normal_form(target) {
            Ok(Some(target)) => target,
            Ok(None) | Err(IrError::BrokenLink | IrError::InvalidType | IrError::UnsizedType) => {
                return Ok(false);
            }
            Err(error) => return Err(error),
        };
        if self
            .called_function_for_signature(properties, target)?
            .is_none()
        {
            return Ok(false);
        }
        Ok(annotation_name(view.name(self, target)?))
    }

    fn intrinsic_cast_function(&self, mut value: ValueId) -> Result<Option<ValueId>, IrError> {
        let mut seen = HashSet::default();
        loop {
            if !seen.insert(value) {
                return Err(IrError::InvalidConstant);
            }
            let data = self.value(value)?;
            match &data.constant {
                Some(Constant::Cast {
                    opcode: Opcode::BitCast | Opcode::AddrSpaceCast,
                    operand,
                }) => {
                    value = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                }
                _ => return Ok(matches!(data.kind, ValueKind::Function(_)).then_some(value)),
            }
        }
    }

    /// Whether a function has LLVM's reserved llvm.* symbol name, including
    /// unrecognized names. This is not an intrinsic signature/catalog lookup.
    pub fn is_intrinsic_function(&self, function: FunctionId) -> Result<bool, IrError> {
        Ok(intrinsic_name(
            self.value_name(self.function(function)?.value)?,
        ))
    }

    fn intrinsic_use_normal_form(&self, mut value: ValueId) -> Result<Option<ValueId>, IrError> {
        let mut seen = HashSet::default();
        while self.value(value)?.kind == ValueKind::Constant {
            match self.fold_scalar_constant(value)? {
                ScalarConstantFold::Value(input) => {
                    if !seen.insert(value) {
                        return Err(IrError::InvalidConstant);
                    }
                    value = input;
                }
                ScalarConstantFold::Literal(_) => return Ok(None),
                ScalarConstantFold::Unevaluated => break,
            }
        }
        Ok(Some(value))
    }

    pub(super) fn check_intrinsic_value_use(
        &self,
        value: ValueId,
        role: IntrinsicUseRole<'_>,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let data = self.value(value)?;
        if !matches!(role, IntrinsicUseRole::AttachedCall)
            && !matches!(data.kind, ValueKind::Function(_))
            && data
                .constant
                .as_ref()
                .is_none_or(|constant| constant.operands().is_empty())
        {
            return Ok(());
        }
        if let IntrinsicUseRole::AttachedCall = role {
            return match self.arc_attached_target(value, view) {
                Ok(Some(_)) => Ok(()),
                Ok(None) => Err(IrError::InvalidIntrinsicUse),
                Err(IrError::BrokenLink | IrError::InvalidType | IrError::UnsizedType)
                    if allow_pending =>
                {
                    Ok(())
                }
                Err(error) => Err(error),
            };
        }
        let root = match self.intrinsic_use_normal_form(value) {
            Ok(Some(value)) => value,
            Ok(None) => return Ok(()),
            Err(IrError::BrokenLink | IrError::InvalidType | IrError::UnsizedType)
                if allow_pending =>
            {
                return Ok(());
            }
            Err(error) => return Err(error),
        };
        if let ValueKind::Function(function) = self.value(root)?.kind {
            let name = view.name(self, root)?;
            if !intrinsic_name(name) {
                return Ok(());
            }
            return match role {
                IntrinsicUseRole::Metadata => Ok(()),
                IntrinsicUseRole::Callee(opcode, properties) => {
                    if self.called_function_for_signature(properties, root)? != Some(function)
                        || opcode != Opcode::Call
                            && (opcode != Opcode::Invoke
                                || InvokeIntrinsic::from_name(name).is_none())
                    {
                        Err(IrError::InvalidIntrinsicUse)
                    } else {
                        Ok(())
                    }
                }
                _ => Err(IrError::InvalidIntrinsicUse),
            };
        }
        if matches!(
            role,
            IntrinsicUseRole::Metadata | IntrinsicUseRole::AnnotationCast
        ) && self.intrinsic_cast_function(root)?.is_some()
        {
            return Ok(());
        }
        // Constructor nodes may remain interned after materialization. Walk only
        // the semantic DAG at this published root, not dead context users.
        let mut pending = vec![root];
        let mut seen = HashSet::default();
        let mut forbidden = false;
        let mut incomplete = false;
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            let value = match self.intrinsic_use_normal_form(value) {
                Ok(Some(value)) => value,
                Ok(None) => continue,
                Err(IrError::BrokenLink | IrError::InvalidType | IrError::UnsizedType)
                    if allow_pending =>
                {
                    incomplete = true;
                    continue;
                }
                Err(error) => return Err(error),
            };
            let data = self.value(value)?;
            if matches!(data.kind, ValueKind::Function(_)) {
                forbidden |= intrinsic_name(view.name(self, value)?);
            } else if let Some(constant) = &data.constant {
                for slot in constant.operands() {
                    match self.operand(*slot)?.value {
                        Some(input) => pending.push(input),
                        None if allow_pending => incomplete = true,
                        None => return Err(IrError::BrokenLink),
                    }
                }
            }
        }
        if forbidden && !(allow_pending && incomplete) {
            Err(IrError::InvalidIntrinsicUse)
        } else {
            Ok(())
        }
    }

    pub(super) fn check_intrinsic_operand_use(
        &self,
        slot: OperandId,
        value: ValueId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let operand = self.operand(slot)?;
        let role = match operand.owner {
            OperandOwner::Constant(_) => return Ok(()),
            OperandOwner::Metadata(_)
            | OperandOwner::MetadataAsValue(_)
            | OperandOwner::DebugRecord(_) => IntrinsicUseRole::Metadata,
            OperandOwner::Instruction(id) => {
                let instruction = self.instruction(id)?;
                if instruction.opcode.is_call_like() {
                    let Some(properties) = view.call(self, id)? else {
                        return if allow_pending {
                            Ok(())
                        } else {
                            Err(IrError::InvalidCall)
                        };
                    };
                    if operand.index == 0 {
                        IntrinsicUseRole::Callee(instruction.opcode, properties)
                    } else if properties.operand_bundles.iter().enumerate().any(
                        |(index, bundle)| {
                            bundle.kind() == Some(OperandBundleKind::ClangArcAttachedCall)
                                && bundle.input_types.len() == 1
                                && properties
                                    .bundle_operand_range(index)
                                    .is_some_and(|range| range.start == operand.index)
                        },
                    ) {
                        IntrinsicUseRole::AttachedCall
                    } else if self.intrinsic_annotation_receiver(id, properties, view)? {
                        IntrinsicUseRole::AnnotationCast
                    } else {
                        IntrinsicUseRole::Data
                    }
                } else {
                    IntrinsicUseRole::Data
                }
            }
            _ => IntrinsicUseRole::Data,
        };
        self.check_intrinsic_value_use(value, role, view, allow_pending)
    }

    pub(super) fn check_intrinsic_instruction(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        for &slot in self.instruction(id)?.operands() {
            if let Some(value) = view.input(self, slot)? {
                self.check_intrinsic_operand_use(slot, value, view, true)?;
            }
        }
        if self.instruction(id)?.opcode.is_call_like()
            && let Some(properties) = view.call(self, id)?
            && let Some(&slot) = self.instruction(id)?.operands().first()
            && let Some(callee) = view.input(self, slot)?
        {
            self.check_special_call_types(properties, callee)?;
        }
        self.check_assume_call(id, view, true)?;
        Ok(())
    }

    pub(super) fn check_intrinsic_name_change(
        &self,
        value: ValueId,
        name: Option<&ValueName>,
    ) -> Result<(), IrError> {
        let ValueKind::Function(function) = self.value(value)?.kind else {
            return Ok(());
        };
        // add_value installs a fresh symbol name before its Function record is
        // published. It has no users to constrain at that construction stage.
        if self
            .functions
            .get(function.slot())
            .and_then(Option::as_ref)
            .is_none()
        {
            return Ok(());
        }
        self.check_intrinsic_immediate_parameters(function, name)?;
        let old = self.value_name(value)?;
        if !intrinsic_name(old)
            && !intrinsic_name(name)
            && !attached_name(old)
            && !attached_name(name)
        {
            return Ok(());
        }
        if intrinsic_name(name) && !self.function(function)?.declaration {
            return Err(IrError::InvalidIntrinsicUse);
        }
        let view = StorageContractView {
            name: Some((value, name)),
            ..StorageContractView::default()
        };
        let mut pending = vec![value];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                if let OperandOwner::Constant(owner) = self.operand(slot)?.owner {
                    pending.push(owner);
                } else {
                    self.check_intrinsic_operand_use(slot, value, view, true)?;
                    if let OperandOwner::Instruction(id) = self.operand(slot)?.owner {
                        self.check_intrinsic_instruction(id, view)?;
                    }
                }
            }
        }
        Ok(())
    }

    pub(super) fn verify_intrinsic_uses(&self) -> Result<(), IrError> {
        for (function, data) in self.functions() {
            if !data.declaration && self.is_intrinsic_function(function)? {
                return Err(IrError::InvalidIntrinsicUse);
            }
        }
        for (slot, operand) in self.operands() {
            if matches!(operand.owner, OperandOwner::Constant(_)) {
                continue;
            }
            if let Some(value) = operand.value {
                self.check_intrinsic_operand_use(
                    slot,
                    value,
                    StorageContractView::default(),
                    false,
                )?;
            }
        }
        Ok(())
    }
}
