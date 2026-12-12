//! Control effects alongside the separate memory-effect queries.
use super::*;

/// Independent promises made by call-site or callee attributes. False means
/// no guarantee is available; no_return and will_return are not complements.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CallBehavior {
    /// Promises that no exception unwinding occurs.
    pub no_unwind: bool,
    /// Promises to return control to the existing call stack (or exhibit UB);
    /// unwinding is allowed, so this does not imply a normal return.
    pub will_return: bool,
    /// Promises not to return normally; unwinding is still allowed.
    pub no_return: bool,
}

impl CallBehavior {
    fn add_attributes(&mut self, attributes: &[&Attribute]) {
        for attribute in attributes {
            match attribute {
                Attribute::Flag(AttributeKind::NoUnwind) => self.no_unwind = true,
                Attribute::Flag(AttributeKind::WillReturn) => self.will_return = true,
                Attribute::Flag(AttributeKind::NoReturn) => self.no_return = true,
                _ => {}
            }
        }
    }
}

/// Whether exception search (phase one) is included when querying unwinding
/// out of a function. Search may skip cleanup landingpads and cleanup pads.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum UnwindMode {
    #[default]
    CleanupOnly,
    IncludeSearch,
}

impl Module {
    /// Whether execution can write memory (including ordering/volatile effects),
    /// unwind or fail to return. Inline assembly's explicit sideeffect flag is
    /// also preserved. This does not imply speculation safety or removability:
    /// terminators, EH pads and debug-like metadata calls need separate handling.
    pub fn instruction_may_have_side_effects(&self, id: InstructionId) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode.is_call_like() {
            let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
            let callee = self
                .operand(operands.callee)?
                .value
                .ok_or(IrError::BrokenLink)?;
            if let ValueKind::InlineAsm(assembly) = self.value(callee)?.kind
                && self.inline_asm(assembly)?.properties.side_effects
            {
                return Ok(true);
            }
        }
        Ok(self.instruction_memory_access(id)?.may_write()
            || self.instruction_may_unwind(id, UnwindMode::CleanupOnly)?
            || !self.instruction_will_return(id)?)
    }

    /// Contextual removal eligibility assuming no semantic uses remain. Uses
    /// native memory/control contracts rather than opcode alone. Terminators,
    /// EH pads, token producers and calls with metadata arguments are
    /// conservatively retained; these include control/debug intrinsics. No
    /// intrinsic/libcall semantics are inferred. This does not authorize moving
    /// or speculating it.
    pub fn instruction_is_removable_if_unused(&self, id: InstructionId) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        if instruction.opcode.is_terminator()
            || matches!(
                instruction.opcode,
                Opcode::LandingPad | Opcode::CatchPad | Opcode::CleanupPad
            )
        {
            return Ok(false);
        }
        if let Some(result) = instruction.result
            && self.value(result)?.ty == TypeRef::TOKEN
        {
            return Ok(false);
        }
        if let Some(properties) = instruction.call_properties()
            && properties.argument_types.contains(&TypeRef::METADATA)
        {
            return Ok(false);
        }
        Ok(!self.instruction_may_have_side_effects(id)?)
    }

    /// Combine control promises from the call site and directly called
    /// function, including referenced groups, constructor identities and one remaining
    /// constant bitcast.
    /// Aliases and indirect calls provide no inferred callee promises. No
    /// function-body or intrinsic-attribute inference is performed.
    pub fn call_behavior(&self, call: InstructionId) -> Result<CallBehavior, IrError> {
        let instruction = self.instruction(call)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let mut result = CallBehavior::default();
        result.add_attributes(&self.call_attributes(call)?);
        let mut callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        callee = self.strip_constant_identities(callee)?;
        if let Some(Constant::Cast {
            opcode: Opcode::BitCast,
            operand,
        }) = self.value(callee)?.constant()
        {
            callee = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            callee = self.strip_constant_identities(callee)?;
        }
        if let ValueKind::Function(function) = self.value(callee)?.kind {
            result.add_attributes(&self.function_attributes(function)?);
        }
        Ok(result)
    }

    /// Whether executing an instruction is guaranteed to transfer control
    /// back, following LLVM's willReturn query. For a call this requires an
    /// explicit willreturn promise, not merely the absence of noreturn.
    /// This does not establish normal return from the containing function.
    pub fn instruction_will_return(&self, id: InstructionId) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        Ok(match instruction.opcode {
            Opcode::Call | Opcode::Invoke | Opcode::CallBr => self.call_behavior(id)?.will_return,
            Opcode::Store => {
                !instruction
                    .memory_properties()
                    .ok_or(IrError::InvalidInstructionData)?
                    .volatile
            }
            _ => true,
        })
    }

    /// Whether unwinding may escape the current function at this instruction.
    /// An invoke inspects its unwind destination, rather than treating its
    /// callee's ability to throw as an automatic escape. Unwind destinations
    /// without an EH pad are conservative.
    pub fn instruction_may_unwind(
        &self,
        id: InstructionId,
        mode: UnwindMode,
    ) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        match instruction.opcode {
            Opcode::Call => Ok(!self.call_behavior(id)?.no_unwind),
            Opcode::Resume => Ok(true),
            Opcode::CleanupPad => Ok(mode == UnwindMode::IncludeSearch),
            Opcode::CleanupRet => match instruction.operand_roles() {
                Some(InstructionOperands::CleanupRet {
                    unwind_destination, ..
                }) => Ok(unwind_destination.is_none()),
                _ => Err(IrError::InvalidException),
            },
            Opcode::CatchSwitch => match instruction.operand_roles() {
                Some(InstructionOperands::CatchSwitch {
                    unwind_destination, ..
                }) => Ok(unwind_destination.is_none()),
                _ => Err(IrError::InvalidException),
            },
            Opcode::Invoke => {
                let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                let destination = self
                    .operand(operands.destinations[1])?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                let ValueKind::Block(block) = self.value(destination)?.kind else {
                    return Err(IrError::InvalidException);
                };
                let mut first = None;
                for &id in self.block(block)?.instructions() {
                    let instruction = self.instruction(id)?;
                    if instruction.opcode != Opcode::Phi {
                        first = Some(instruction);
                        break;
                    }
                }
                match first {
                    Some(pad) if pad.opcode == Opcode::LandingPad => {
                        self.landing_pad_may_unwind(pad, mode)
                    }
                    Some(pad) if matches!(pad.opcode, Opcode::CatchSwitch | Opcode::CleanupPad) => {
                        Ok(false)
                    }
                    _ => Ok(true),
                }
            }
            _ => Ok(false),
        }
    }

    fn landing_pad_may_unwind(
        &self,
        pad: InstructionRef<'_>,
        mode: UnwindMode,
    ) -> Result<bool, IrError> {
        let properties = pad
            .landing_pad_properties()
            .ok_or(IrError::InvalidException)?;
        if properties.cleanup {
            return Ok(mode == UnwindMode::IncludeSearch);
        }
        let Some(InstructionOperands::LandingPad { clauses }) = pad.operand_roles() else {
            return Err(IrError::InvalidException);
        };
        for (&slot, &kind) in clauses.iter().zip(&properties.clauses) {
            let clause = self.value(self.operand(slot)?.value.ok_or(IrError::BrokenLink)?)?;
            if kind == LandingPadClause::Catch && matches!(clause.constant(), Some(Constant::Null))
            {
                return Ok(false);
            }
            if kind == LandingPadClause::Filter
                && matches!(
                    self.resolve_type(&self.types[clause.ty])
                        .map_err(|_| IrError::InvalidType)?,
                    Type::Array { count: 0, .. }
                )
            {
                return Ok(false);
            }
        }
        Ok(true)
    }
}
