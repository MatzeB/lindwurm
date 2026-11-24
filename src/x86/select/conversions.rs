//! Conversions between scalar floating-point and integer values (Python's `_isel_fp_conversion`,
//! `_isel_u64_to_fp`).
use super::extension::ExtensionKind;
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureAVX;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use crate::x86::registers::CLS_VR128;

impl Selector<'_> {
    fn float_width(ty: &LlvmType) -> Result<u32> {
        match ty {
            LlvmType::Float => Ok(32),
            LlvmType::Double => Ok(64),
            other => Err(format!("Unsupported floating-point type {other:?}")),
        }
    }

    /// `u64` to floating point: for the upper half, convert `((x >> 1) | (x & 1))` and double. The
    /// sticky low bit preserves round-to-nearest-even.
    fn u64_to_fp(
        &mut self,
        instruction: OperationId,
        source: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        let block = self.parent(instruction);
        let input = self.input_of(source);
        let shifted = self.build(
            MachineBuilder::new(SHR64ri, block)
                .reg("src1", input)
                .imm("src2", 1),
        )?;
        let half = shifted.result("dst");
        let input = self.input_of(source);
        let low = self.build(
            MachineBuilder::new(AND64ri32, block)
                .reg("src1", input)
                .imm("src2", 1),
        )?;
        let sticky = low.result("dst");
        let merged = self.build(
            MachineBuilder::new(OR64rr, block)
                .reg("src1", Input::Now(half))
                .reg("src2", Input::Now(sticky)),
        )?;
        let rounded_half = merged.result("dst");
        let convert = if width == 32 {
            CVTSI642SSrr
        } else {
            CVTSI642SDrr
        };
        let small = self.register_move(block, convert, source)?;
        let large_half = self.register_move(block, convert, rounded_half)?;
        let add = if width == 32 { ADDSSrr } else { ADDSDrr };
        let doubled = self.build(
            MachineBuilder::new(add, block)
                .reg("src1", Input::Now(large_half))
                .reg("src2", Input::Now(large_half)),
        )?;
        let large = doubled.result("dst");
        let to_int = if width == 32 {
            MOVPDI2DIrr
        } else {
            MOVPQIto64rr
        };
        let small_bits = self.register_move(block, to_int, small)?;
        let large_bits = self.register_move(block, to_int, large)?;
        let input = self.input_of(source);
        let second = self.input_of(source);
        let test = self.build(
            MachineBuilder::new(TEST64rr, block)
                .reg("src1", input)
                .reg("src2", second),
        )?;
        let flags = test.result("eflags");
        let opcode = if width > 32 { CMOV64rr } else { CMOV32rr };
        let bits = self.cmov(opcode, block, flags, CondCode::SIGN, small_bits, large_bits)?;
        let to_fp = if width == 32 {
            MOVDI2PDIrr
        } else {
            MOV64toPQIrr
        };
        self.register_move(block, to_fp, bits)
    }

    /// `fpext`, `fptrunc`, `sitofp`, `uitofp`, `fptosi` and `fptoui` of scalars.
    pub(super) fn select_fp_conversion(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let result = matchers::result_value(self.cx, instruction);
        let (source_type, dest_type) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        );
        if source_type == LlvmType::X86Fp80 || dest_type == LlvmType::X86Fp80 {
            return Err("x87 floating-point values are not selected yet".into());
        }
        let block = self.parent(instruction);
        let mut operand = source;
        let opcode;
        match op {
            GenericOp::Fpext if source_type == LlvmType::Float && dest_type == LlvmType::Double => {
                opcode = CVTSS2SDrr
            }
            GenericOp::Fptrunc
                if source_type == LlvmType::Double && dest_type == LlvmType::Float =>
            {
                opcode = CVTSD2SSrr
            }
            GenericOp::Sitofp | GenericOp::Uitofp => {
                let width = Self::float_width(&dest_type)?;
                let LlvmType::Integer(bits) = source_type else {
                    return Err("Integer/FP conversion requires at most i64".into());
                };
                if bits > 64 {
                    return Err("Integer/FP conversion requires at most i64".into());
                }
                if bits < 32 {
                    // Extended to 32 bits, a narrow integer converts as a signed i32, whichever
                    // way it is to be read.
                    operand = self.extended(block, source, bits, 32, op == GenericOp::Sitofp)?;
                    let opcode = if width == 64 { CVTSI2SDrr } else { CVTSI2SSrr };
                    return Ok(Selected::Value(self.register_move(block, opcode, operand)?));
                }
                if bits != 32 && bits != 64 {
                    return Err("Integer/FP conversion requires i32 or i64".into());
                }
                let mut wide = bits == 64;
                if op == GenericOp::Uitofp {
                    let nneg = crate::mir::generic::Flags::keyword_bit("nneg").expect("nneg");
                    let flagged = matches!(matchers::generic(self.cx, instruction),
                        GenericProps::Cast(cast) if cast.flags.contains(nneg));
                    if !(flagged
                        || self.already_extended(
                            source,
                            bits - 1,
                            bits,
                            ExtensionKind::Zero,
                            instruction,
                        )?)
                    {
                        // nneg makes a negative input poison. Otherwise, known zero bits can
                        // prove the signed conversion safe.
                        if wide {
                            return Ok(Selected::Value(self.u64_to_fp(
                                instruction,
                                source,
                                width,
                            )?));
                        }
                        // A 32-bit copy zeroes the upper half, making u32 a positive i64.
                        operand = self.register_move(block, MOV32rr, source)?;
                        wide = true;
                    }
                }
                opcode = match (wide, width == 64) {
                    (false, false) => CVTSI2SSrr,
                    (false, true) => CVTSI2SDrr,
                    (true, false) => CVTSI642SSrr,
                    (true, true) => CVTSI642SDrr,
                };
            }
            GenericOp::Fptosi | GenericOp::Fptoui => {
                let width = Self::float_width(&source_type)?;
                let LlvmType::Integer(bits) = dest_type else {
                    return Err("FP/integer conversion requires at most i64".into());
                };
                if bits > 64 {
                    return Err("FP/integer conversion requires at most i64".into());
                }
                if bits < 32 {
                    // Every value a narrow result can take, unsigned too, is an i32.
                    let opcode = if width == 64 {
                        CVTTSD2SIrr
                    } else {
                        CVTTSS2SIrr
                    };
                    return Ok(Selected::Value(self.register_move(block, opcode, operand)?));
                }
                if bits != 32 && bits != 64 {
                    return Err("FP/integer conversion requires i32 or i64".into());
                }
                let mut wide = bits == 64;
                if op == GenericOp::Fptoui {
                    if wide {
                        return Err("FPToUI i64 must be lowered before selection".into());
                    }
                    // Valid u32 results fit signed i64; only the low 32 bits are used.
                    wide = true;
                }
                opcode = match (wide, width == 64) {
                    (false, false) => CVTTSS2SIrr,
                    (false, true) => CVTTSD2SIrr,
                    (true, false) => CVTTSS2SI64rr,
                    (true, true) => CVTTSD2SI64rr,
                };
            }
            _ => return Err("Unsupported floating-point conversion".into()),
        }
        let memory = match opcode {
            o if o == CVTSI2SSrr => Some((CVTSI2SSrm, VCVTSI2SSrm)),
            o if o == CVTSI2SDrr => Some((CVTSI2SDrm, VCVTSI2SDrm)),
            o if o == CVTSI642SSrr => Some((CVTSI642SSrm, VCVTSI642SSrm)),
            o if o == CVTSI642SDrr => Some((CVTSI642SDrm, VCVTSI642SDrm)),
            _ => None,
        };
        if operand == source
            && let Some((legacy, vex)) = memory
        {
            let fold = Fold {
                hoist_consumer: Some(instruction),
                ..Fold::default()
            };
            if let Some((load, address)) = self.match_load_address_operand(source, &fold)? {
                let LlvmType::Integer(source_bits) = source_type else {
                    unreachable!()
                };
                let memory_bits = match matchers::generic(self.cx, load) {
                    GenericProps::Load(l) => l.memory_bits.map_or(source_bits, |m| m as u32),
                    _ => source_bits,
                };
                if memory_bits == source_bits {
                    let avx = self.policy.features.contains(FeatureAVX);
                    let state = self.state_input(load);
                    let mut builder = MachineBuilder::new(if avx { vex } else { legacy }, block)
                        .state(Input::Later(state));
                    if avx {
                        // The upper lanes come from an arbitrary value made after the operation.
                        builder = builder.reg("src1", Input::Empty);
                    }
                    let builder = self.with_address(builder, "src", &address, false)?;
                    let built = self.build(builder)?;
                    if avx {
                        let undefined = self.undef_value(CLS_VR128, block);
                        self.cx.set_operand(built.empty[0], Some(undefined));
                    }
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                    return Ok(Selected::Value(built.result("dst")));
                }
            }
        }
        Ok(Selected::Value(self.register_move(block, opcode, operand)?))
    }
}
