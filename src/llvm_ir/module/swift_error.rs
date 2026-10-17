//! Swift error storage contracts for checked edits and final verification.
use super::*;

/// Read a proposed local edit without publishing properties or use links.
#[derive(Clone, Copy, Default)]
pub(super) struct SwiftErrorView<'a> {
    pub operand: Option<(OperandId, ValueId)>,
    pub alloca: Option<(InstructionId, &'a AllocaProperties)>,
    pub call: Option<(InstructionId, &'a CallProperties)>,
    pub parameter: Option<(FunctionId, usize, &'a [Attribute])>,
}

impl SwiftErrorView<'_> {
    fn input(&self, module: &Module, slot: OperandId) -> Result<Option<ValueId>, IrError> {
        if let Some((changed, value)) = self.operand
            && changed == slot
        {
            return Ok(Some(value));
        }
        Ok(module.operand(slot)?.value)
    }

    fn parameter<'a>(
        &'a self,
        module: &'a Module,
        function: FunctionId,
        index: usize,
    ) -> Result<Option<&'a [Attribute]>, IrError> {
        if let Some((changed, argument, attributes)) = self.parameter
            && changed == function
            && argument == index
        {
            return Ok(Some(attributes));
        }
        Ok(module.function(function)?.argument_attributes(index))
    }

    fn alloca<'a>(
        &'a self,
        module: &'a Module,
        id: InstructionId,
    ) -> Result<Option<&'a AllocaProperties>, IrError> {
        if let Some((changed, properties)) = self.alloca
            && changed == id
        {
            return Ok(Some(properties));
        }
        Ok(module.instruction(id)?.alloca_properties())
    }

    fn call<'a>(
        &'a self,
        module: &'a Module,
        id: InstructionId,
    ) -> Result<Option<&'a CallProperties>, IrError> {
        if let Some((changed, properties)) = self.call
            && changed == id
        {
            return Ok(Some(properties));
        }
        Ok(module.instruction(id)?.call_properties())
    }
}

fn marked(attributes: &[Attribute]) -> bool {
    attributes
        .iter()
        .any(|attribute| attribute.kind() == Some(AttributeKind::SwiftError))
}

impl Module {
    /// Whether a value currently carries the swifterror storage contract:
    /// an attributed function argument or a flagged alloca. Other values are
    /// false. This inspects installed flags, not full validity; verify the IR
    /// before relying on the contract's restrictions on uses.
    pub fn is_swift_error_value(&self, value: ValueId) -> Result<bool, IrError> {
        self.swift_error_value(value, SwiftErrorView::default())
    }

    fn swift_error_value(&self, value: ValueId, view: SwiftErrorView<'_>) -> Result<bool, IrError> {
        Ok(match self.value(value)?.kind {
            ValueKind::Argument { function, index } => marked(
                view.parameter(self, function, index)?
                    .ok_or(IrError::BrokenLink)?,
            ),
            ValueKind::Instruction(id) if self.instruction(id)?.opcode == Opcode::Alloca => view
                .alloca(self, id)?
                .is_some_and(|properties| properties.swifterror),
            _ => false,
        })
    }

    // None means a staged callee might still provide the attribute. Avoid
    // comparing whole prototypes unless a direct declaration actually marks
    // this parameter, keeping ordinary large call argument lists linear.
    fn swift_error_call_argument(
        &self,
        id: InstructionId,
        properties: &CallProperties,
        index: usize,
        view: SwiftErrorView<'_>,
    ) -> Result<Option<bool>, IrError> {
        if properties
            .argument_attributes
            .get(index)
            .is_some_and(|attributes| marked(attributes))
        {
            return Ok(Some(true));
        }
        let instruction = self.instruction(id)?;
        let Some(&callee) = instruction.operands.first() else {
            return Err(IrError::InvalidCall);
        };
        let Some(callee) = view.input(self, callee)? else {
            return Ok(None);
        };
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(Some(false));
        };
        if !view.parameter(self, function, index)?.is_some_and(marked) {
            return Ok(Some(false));
        }
        Ok(Some(
            self.called_function_for_signature(properties, callee)?
                .is_some(),
        ))
    }

    fn check_swift_error_alloca(
        &self,
        id: InstructionId,
        view: SwiftErrorView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let Some(properties) = view.alloca(self, id)? else {
            return Ok(());
        };
        if !properties.swifterror {
            return Ok(());
        }
        match self.resolve_type(&properties.allocated_type) {
            Ok(Type::Pointer { .. } | Type::TypedPointer { .. }) => {}
            Err(TypeQueryError::UnknownName(_)) if allow_pending => return Ok(()),
            _ => return Err(IrError::InvalidAlloca),
        }
        let instruction = self.instruction(id)?;
        let Some(InstructionOperands::Alloca { count }) = instruction.operand_roles() else {
            return Err(IrError::InvalidAlloca);
        };
        if let Some(count) = count {
            let Some(value) = view.input(self, count)? else {
                return if allow_pending {
                    Ok(())
                } else {
                    Err(IrError::BrokenLink)
                };
            };
            let one = match self.value(value)?.constant.as_ref() {
                Some(Constant::Integer(integer)) => integer.as_bigint() == &BigInt::from(1_u8),
                Some(Constant::Bool(value)) => *value,
                _ => false,
            };
            if !one {
                return Err(IrError::InvalidAlloca);
            }
        }
        Ok(())
    }

    /// Local use/provenance checks for one hypothetical assigned slot. Batch
    /// editors install all final links before invoking this, so related store
    /// operands can change atomically. Metadata/debug uses are not LLVM Users.
    pub(super) fn check_swift_error_operand(
        &self,
        slot: OperandId,
        value: ValueId,
        mut view: SwiftErrorView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        view.operand = Some((slot, value));
        let operand = self.operand(slot)?;
        let OperandOwner::Instruction(id) = operand.owner else {
            return Ok(());
        };
        let instruction = self.instruction(id)?;
        if instruction.opcode == Opcode::Alloca {
            self.check_swift_error_alloca(id, view, allow_pending)?;
        }
        let is_swift = self.swift_error_value(value, view)?;
        match instruction.opcode {
            Opcode::Load => {}
            Opcode::Store => {
                // LLVM checks the store as a User: a self-store is permitted
                // because its address is the swifterror value too.
                let Some(&address) = instruction.operands.get(1) else {
                    return Err(IrError::InvalidOperandCount);
                };
                let address = view.input(self, address)?;
                let stored = view.input(self, instruction.operands[0])?;
                if is_swift && address.is_some_and(|address| address != value) {
                    return Err(IrError::InvalidSwiftError);
                }
                if let Some(stored) = stored
                    && self.swift_error_value(stored, view)?
                    && address.is_some_and(|address| address != stored)
                {
                    return Err(IrError::InvalidSwiftError);
                }
                if !allow_pending && address.is_none() {
                    return Err(IrError::BrokenLink);
                }
            }
            Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
                if is_swift && instruction.opcode == Opcode::CallBr {
                    return Err(IrError::InvalidSwiftError);
                }
                let Some(properties) = view.call(self, id)? else {
                    return if allow_pending {
                        Ok(())
                    } else {
                        Err(IrError::InvalidCall)
                    };
                };
                if operand.index == 0 {
                    for (index, &argument) in instruction
                        .operands
                        .iter()
                        .skip(1)
                        .take(properties.argument_types.len())
                        .enumerate()
                    {
                        if let Some(value) = view.input(self, argument)? {
                            self.check_swift_error_call_input(
                                id,
                                properties,
                                index,
                                value,
                                view,
                                allow_pending,
                            )?;
                        }
                    }
                } else if operand.index <= properties.argument_types.len() {
                    self.check_swift_error_call_input(
                        id,
                        properties,
                        operand.index - 1,
                        value,
                        view,
                        allow_pending,
                    )?;
                }
            }
            _ if is_swift => return Err(IrError::InvalidSwiftError),
            _ => {}
        }
        Ok(())
    }

    fn check_swift_error_call_input(
        &self,
        id: InstructionId,
        properties: &CallProperties,
        index: usize,
        value: ValueId,
        view: SwiftErrorView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let swift = self.swift_error_value(value, view)?;
        let contract = self.swift_error_call_argument(id, properties, index, view)?;
        if swift && contract == Some(false) || swift && contract.is_none() && !allow_pending {
            return Err(IrError::InvalidSwiftError);
        }
        let fixed = match &properties.function_type {
            Some(Type::Function { parameters, .. }) => parameters.len(),
            _ => properties.argument_types.len(),
        };
        // LLVM's call verifier checks origins for fixed parameters. Variadic
        // attributes retain their existing separate signature restrictions.
        if index < fixed && contract == Some(true) && !swift {
            return Err(IrError::InvalidSwiftError);
        }
        Ok(())
    }

    pub(super) fn check_swift_error_instruction(
        &self,
        id: InstructionId,
        view: SwiftErrorView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode == Opcode::Alloca {
            self.check_swift_error_alloca(id, view, allow_pending)?;
        }
        for &slot in &instruction.operands {
            if let Some(value) = view.input(self, slot)? {
                self.check_swift_error_operand(slot, value, view, allow_pending)?;
            }
        }
        Ok(())
    }

    pub(super) fn check_swift_error_users(
        &self,
        value: ValueId,
        view: SwiftErrorView<'_>,
    ) -> Result<(), IrError> {
        for &slot in self.value(value)?.uses() {
            self.check_swift_error_operand(slot, value, view, true)?;
        }
        Ok(())
    }
}
