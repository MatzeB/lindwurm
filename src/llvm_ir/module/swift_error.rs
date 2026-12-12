//! Swift error storage contracts for checked edits and final verification.
use super::*;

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
        self.swift_error_value(value, StorageContractView::default())
    }

    fn swift_error_value(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<bool, IrError> {
        Ok(match self.value(value)?.kind {
            ValueKind::Argument { function, index } => marked(
                view.parameter(self, function, index as usize)?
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
        view: StorageContractView<'_>,
    ) -> Result<Option<bool>, IrError> {
        if properties
            .argument_attributes
            .get(index)
            .is_some_and(|attributes| marked(attributes))
        {
            return Ok(Some(true));
        }
        let instruction = self.instruction(id)?;
        let Some(&callee) = instruction.operands().first() else {
            return Err(IrError::InvalidCall);
        };
        let Some(callee) = view.input(self, callee)? else {
            return Ok(None);
        };
        let Some(callee) = self.constant_identity_if_ready(callee)? else {
            return Ok(None);
        };
        let Some(function) = self.called_function_for_signature(properties, callee)? else {
            return Ok(Some(false));
        };
        if !view.parameter(self, function, index)?.is_some_and(marked) {
            return Ok(Some(false));
        }
        Ok(Some(true))
    }

    fn check_swift_error_alloca(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let Some(properties) = view.alloca(self, id)? else {
            return Ok(());
        };
        if !properties.swifterror {
            return Ok(());
        }
        match self.resolve_type(&self.types[properties.allocated_type]) {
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
            let one = match self.value(value)?.constant() {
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
        mut view: StorageContractView<'_>,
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
                let Some(&address) = instruction.operands().get(1) else {
                    return Err(IrError::InvalidOperandCount);
                };
                let address = view.input(self, address)?;
                let stored = view.input(self, instruction.operands()[0])?;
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
                        .operands()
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
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let swift = self.swift_error_value(value, view)?;
        let contract = self.swift_error_call_argument(id, properties, index, view)?;
        if swift && contract == Some(false) || swift && contract.is_none() && !allow_pending {
            return Err(IrError::InvalidSwiftError);
        }
        let fixed = match properties.function_type.map(|ty| &self.types[ty]) {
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
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode == Opcode::Alloca {
            self.check_swift_error_alloca(id, view, allow_pending)?;
        }
        for &slot in instruction.operands() {
            if let Some(value) = view.input(self, slot)? {
                self.check_swift_error_operand(slot, value, view, allow_pending)?;
            }
        }
        Ok(())
    }

    pub(super) fn check_swift_error_users(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let mut pending = vec![value];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for slot in self.uses(value)? {
                self.check_swift_error_operand(slot, value, view, true)?;
                if let OperandOwner::Constant(owner) = self.operand(slot)?.owner {
                    pending.push(owner);
                }
            }
        }
        Ok(())
    }
}
