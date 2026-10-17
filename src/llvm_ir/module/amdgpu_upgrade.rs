//! Native reader conversion of obsolete AMDGPU atomic increment/decrement calls.
use super::*;
use num_traits::ToPrimitive;

#[derive(Clone, Copy)]
enum LegacyAtomic {
    Increment,
    Decrement,
}

impl LegacyAtomic {
    fn from_name(name: &[u8]) -> Option<Self> {
        if name.starts_with(b"llvm.amdgcn.atomic.inc.") {
            Some(Self::Increment)
        } else if name.starts_with(b"llvm.amdgcn.atomic.dec.") {
            Some(Self::Decrement)
        } else {
            None
        }
    }
    fn operation(self) -> AtomicRmwOperation {
        match self {
            Self::Increment => AtomicRmwOperation::UIncWrap,
            Self::Decrement => AtomicRmwOperation::UDecWrap,
        }
    }
}

impl Module {
    fn legacy_atomic_order(&self, value: ValueId) -> Result<AtomicOrdering, IrError> {
        let value = self.value(value)?;
        let code = match (&value.ty, &value.constant) {
            (Type::Integer(1), Some(Constant::Bool(value))) => Some(u64::from(*value)),
            (Type::Integer(bits), Some(Constant::Integer(value))) => {
                let raw = value.to_bigint();
                if raw < BigInt::from(0) {
                    if *bits > 64 {
                        None
                    } else {
                        (raw + (BigInt::from(1_u8) << bits)).to_u64()
                    }
                } else {
                    raw.to_u64()
                }
            }
            _ => None,
        };
        Ok(match code {
            Some(2) => AtomicOrdering::Monotonic,
            Some(4) => AtomicOrdering::Acquire,
            Some(5) => AtomicOrdering::Release,
            Some(6) => AtomicOrdering::AcqRel,
            _ => AtomicOrdering::SeqCst,
        })
    }

    /// Fresh-reader-only operation. The parser discards the module on failure.
    /// Uses the conservative ordering, scope and volatility rules of LLVM's
    /// AutoUpgrade.cpp. No target instruction/register definitions are needed.
    pub(crate) fn upgrade_legacy_amdgpu_atomics(&mut self) -> Result<usize, IrError> {
        let mut declarations = Vec::new();
        for (id, f) in self.functions() {
            if let Some(kind) = self
                .value_name(f.value)?
                .and_then(super::super::ValueName::as_bytes)
                .and_then(LegacyAtomic::from_name)
            {
                if !f.declaration {
                    return Err(IrError::InvalidDeclaration);
                }
                declarations.push((id, kind));
            }
        }
        if declarations.is_empty() {
            return Ok(0);
        }
        let scope = self.intern_sync_scope(b"agent".to_vec());
        let mut count = 0;
        for (function, kind) in declarations {
            let function_value = self.function(function)?.value;
            let mut calls = Vec::new();
            for &slot in self.value(function_value)?.uses() {
                let operand = self.operand(slot)?;
                if let OperandOwner::Instruction(id) = operand.owner
                    && self
                        .instruction(id)?
                        .call_operands()
                        .is_some_and(|call| call.callee == slot)
                {
                    calls.push(id);
                }
            }
            for call in calls {
                let instruction = self.instruction(call)?;
                let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
                // LLVM rejects malformed operand counts here. In particular,
                // replacing invoke/callbr with a non-terminator would break CFG.
                if instruction.opcode != Opcode::Call
                    || instruction.operands.len() != 6
                    || operands.arguments.len() != 5
                {
                    return Err(IrError::InvalidCall);
                }
                let pointer_slot = operands.arguments[0];
                let value_slot = operands.arguments[1];
                let input = |slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink);
                let pointer = input(pointer_slot)?;
                let value = input(value_slot)?;
                let ordering = self.legacy_atomic_order(input(operands.arguments[2])?)?;
                let flag = self.value(input(operands.arguments[4])?)?;
                let volatile = !matches!(&flag.constant, Some(Constant::Bool(false)))
                    && !matches!(&flag.constant, Some(Constant::Integer(value)) if value.to_bigint() == BigInt::from(0));
                let bits = self.atomic_access_size_bits(&self.value(value)?.ty, false)?;
                let properties = AtomicRmwProperties {
                    operation: kind.operation(),
                    volatile,
                    atomic: AtomicAccess {
                        ordering,
                        sync_scope: Some(scope),
                        elementwise: false,
                    },
                    // IRBuilder's unspecified RMW alignment uses store size,
                    // independent of an ABI alignment override in the layout.
                    alignment: Some(bits / 8),
                };
                self.replace_instruction_state_with_slots(
                    call,
                    Opcode::AtomicRmw,
                    InstructionData::AtomicRmw(Some(properties)),
                    &[pointer, value],
                    &[Some(pointer_slot), Some(value_slot)],
                )?;
                self.instructions[call.slot]
                    .as_mut()
                    .unwrap()
                    .metadata
                    .retain(|attachment| {
                        matches!(attachment.kind.as_bytes(), b"dbg" | b"annotation")
                    });
                count += 1;
            }
            self.retire_upgraded_intrinsic_declaration(function)?;
        }
        Ok(count)
    }
}
