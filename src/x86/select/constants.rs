//! Selecting constants and undefined values (Python's `_isel_native_int_constant`,
//! `_isel_int_constant`, `_isel_undef_value`).
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericProps, LlvmType, Type};
use crate::x86::builder::MachineBuilder;
use crate::x86::instructions::{MOV32ri, MOV64ri, MOV64ri32};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

impl Selector<'_> {
    /// The logical width of an integer, or the carrier width of a legalized scalar.
    pub fn gpr_bits(&self, value: ValueId) -> Result<u32> {
        match matchers::value_type(self.cx, value) {
            LlvmType::Integer(bits) => return Ok(bits),
            LlvmType::Pointer { .. } => return Ok(64),
            _ => {}
        }
        match &self.cx.value(value).ty {
            Type::Scalar { bits, .. } => Ok(*bits),
            _ => Err("Expected an integer or legalized scalar value".into()),
        }
    }

    pub(super) fn select_iconst(&mut self, operation: OperationId) -> Result<Selected> {
        let GenericProps::IConst(constant) = matchers::generic(self.cx, operation).clone() else {
            return Err("g.iconst without its value".into());
        };
        let result = self.cx.operation(operation).results()[0];
        // All bits of its carrier, which holds the value itself: what reads an `i16` -5 may rely on
        // its sign extension (`constant_extension()`), as the callee of a `signext` argument does.
        // Not more: a negative i32 fits a MOV32ri, which is shorter than the MOV64ri32 of a 64-bit
        // value.
        let bits = match self.cx.value(result).ty.unconstrained() {
            Type::Scalar { bits, .. } => *bits,
            _ => self.gpr_bits(result)?,
        };
        Ok(Selected::Value(self.int_constant(&constant.value, bits)?))
    }

    /// A constant in a register, made in the entry block: a 32-bit move zero-extends.
    pub fn int_constant(&mut self, value: &BigInt, bits: u32) -> Result<ValueId> {
        if !(0 < bits && bits <= 64) {
            return Err("Integer constant width not supported".into());
        }
        let modulus = BigInt::from(1) << bits;
        let value = ((value % &modulus) + &modulus) % &modulus;
        let (opcode, immediate) = if value < BigInt::from(1u64 << 32) {
            (MOV32ri, value.to_i128().expect("fits"))
        } else if value >= (BigInt::from(1) << 64) - (BigInt::from(1) << 31) {
            {
                let wrapped: BigInt = &value - (BigInt::from(1) << 64);
                (MOV64ri32, wrapped.to_i128().expect("fits"))
            }
        } else {
            (MOV64ri, value.to_i128().expect("fits"))
        };
        let built = MachineBuilder::new(opcode, self.entry)
            .imm("src", immediate)
            .build(self.cx)?;
        Ok(built.result("dst"))
    }

    /// Bits nobody chose: a fresh `arbitrary` of the register class of the type, in the block of
    /// the read (each read has its own undef, `split_undefined_reads`).
    pub(super) fn select_undef(&mut self, operation: OperationId) -> Result<Selected> {
        let result = self.cx.operation(operation).results()[0];
        let ty = self.cx.value(result).ty.clone();
        let llvm = matchers::value_type(self.cx, result);
        if matches!(llvm, crate::mir::LlvmType::Vector { .. }) {
            super::vectors::vector_bits(&llvm)?;
            return Ok(Selected::Value(self.bits128(0)?));
        }
        if llvm == crate::mir::LlvmType::X86Fp80 {
            return Ok(Selected::Value(self.bits128(0)?));
        }
        let class = self.register_class_for(&ty)?;
        let block = self.parent(operation);
        Ok(Selected::Value(self.undef_value(class, block)))
    }
}
