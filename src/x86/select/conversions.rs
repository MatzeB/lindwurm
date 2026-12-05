//! Conversions between scalar floating-point and integer values (Python's `_isel_fp_conversion`,
//! `_isel_u64_to_fp`).
use super::extension::ExtensionKind;
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureAVX, FeatureAVX512, FeatureVLX};
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use crate::x86::registers::{CLS_VR128, CLS_VR128X};

impl Selector<'_> {
    fn float_width(ty: &LlvmType) -> Result<u32> {
        match ty {
            LlvmType::Float => Ok(32),
            LlvmType::Double => Ok(64),
            other => Err(format!("Unsupported floating-point type {other:?}")),
        }
    }

    /// u64 to double as LLVM's x86 lowering does without AVX-512: put the low and high 32-bit
    /// halves into the mantissas of 2**52 and 2**84 (`punpckldq` with their exponent words),
    /// subtract those exactly, and add the two parts with a single rounding. Five instructions
    /// where the halving sequence of `u64_to_fp` takes thirteen (Python `_isel_u64_to_double`).
    fn u64_to_double(&mut self, block: crate::ir::BlockId, source: ValueId) -> Result<ValueId> {
        let vector = self.register_move(block, MOV64toPQIrr, source)?;
        let exponents = self.constant_bits(0x45300000 << 32 | 0x43300000, 0, 128)?;
        let unpack = self.build(
            MachineBuilder::new(PUNPCKLDQrr, block)
                .reg("src1", Input::Now(vector))
                .reg("src2", Input::Now(exponents)),
        )?;
        let parts = unpack.result("dst");
        let biases = self.constant_bits(0x4530000000000000 << 64 | 0x4330000000000000, 0, 128)?;
        let subtract = self.build(
            MachineBuilder::new(SUBPDrr, block)
                .reg("src1", Input::Now(parts))
                .reg("src2", Input::Now(biases)),
        )?;
        let values = subtract.result("dst");
        let upper = self.vector_binary_imm(block, SHUFPDrri, values, values, 1)?;
        let add = self.build(
            MachineBuilder::new(ADDSDrr, block)
                .reg("src1", Input::Now(upper))
                .reg("src2", Input::Now(values)),
        )?;
        Ok(add.result("dst"))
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
        if width == 64 {
            return self.u64_to_double(block, source);
        }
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
    /// `sitofp`/`uitofp` of an `fptosi`/`fptoui` of a float or double, as two packed conversions
    /// of the low lane in the `sitofp`'s block, or none (Python `_isel_fp_round_trip`).
    ///
    /// The value stays in its XMM register instead of going to a GPR and back, which costs
    /// latency, and the packed forms write the whole register, so they have no false dependency
    /// either. The other lanes convert whatever the register holds, unread. LLVM's
    /// `lowerFPToIntToFP()` does the same, without asking whether the integer has other readers,
    /// which keep their own scalar conversion.
    fn fp_round_trip(&mut self, instruction: OperationId) -> Result<Option<ValueId>> {
        use crate::x86::features::{FeatureAVX512, FeatureDQI, FeatureVLX};
        let integer = matchers::data_inputs(self.cx, instruction)[0];
        if !matchers::matches(self.cx, integer, &[GenericOp::Fptosi, GenericOp::Fptoui]) {
            return Ok(None);
        }
        let to_integer = matchers::defining_op(self.cx, integer).expect("a conversion");
        let source = matchers::data_inputs(self.cx, to_integer)[0];
        let float_bits = |ty: &LlvmType| match ty {
            LlvmType::Float => Some(32u32),
            LlvmType::Double => Some(64),
            _ => None,
        };
        let (Some(source_bits), Some(dest_bits)) = (
            float_bits(&matchers::value_type(self.cx, source)),
            float_bits(&matchers::value_type(
                self.cx,
                matchers::result_value(self.cx, instruction),
            )),
        ) else {
            return Ok(None);
        };
        let LlvmType::Integer(bits @ (32 | 64)) = matchers::value_type(self.cx, integer) else {
            return Ok(None);
        };
        let signed_to = self.cx.opcode(to_integer) == GenericOp::Fptosi.id();
        let signed_from = self.cx.opcode(instruction) == GenericOp::Sitofp.id()
            || matches!(matchers::generic(self.cx, instruction),
                crate::mir::GenericProps::Cast(c) if c.flags.0 & 16 != 0);
        let features = &self.policy.features;
        if !(features.contains(FeatureAVX512)
            && features.contains(FeatureDQI)
            && features.contains(FeatureVLX)
            || bits == 32 && signed_to && signed_from)
        {
            return Ok(None);
        }
        let to_op = match (source_bits, bits, signed_to) {
            (32, 32, true) => CVTTPS2DQrr,
            (64, 32, true) => CVTTPD2DQrr,
            (32, 64, true) => VCVTTPS2QQZ128rr,
            (64, 64, true) => VCVTTPD2QQZ128rr,
            (32, 32, false) => VCVTTPS2UDQZ128rr,
            (64, 32, false) => VCVTTPD2UDQZ128rr,
            (32, 64, false) => VCVTTPS2UQQZ128rr,
            _ => VCVTTPD2UQQZ128rr,
        };
        let from_op = match (dest_bits, bits, signed_from) {
            (32, 32, true) => CVTDQ2PSrr,
            (64, 32, true) => CVTDQ2PDrr,
            (32, 64, true) => VCVTQQ2PSZ128rr,
            (64, 64, true) => VCVTQQ2PDZ128rr,
            (32, 32, false) => VCVTUDQ2PSZ128rr,
            (64, 32, false) => VCVTUDQ2PDZ128rr,
            (32, 64, false) => VCVTUQQ2PSZ128rr,
            _ => VCVTUQQ2PDZ128rr,
        };
        let block = self.parent(instruction);
        let lanes = self.register_move(block, to_op, source)?;
        Ok(Some(self.register_move(block, from_op, lanes)?))
    }

    pub(super) fn select_fp_conversion(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        if matches!(op, GenericOp::Sitofp | GenericOp::Uitofp)
            && let Some(result) = self.fp_round_trip(instruction)?
        {
            return Ok(Selected::Value(result));
        }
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
                        if self.policy.features.contains(FeatureAVX512) {
                            return Ok(Selected::Value(self.native_unsigned_to_fp(
                                instruction,
                                source,
                                bits,
                                width,
                            )?));
                        }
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

    /// AVX-512F scalar unsigned conversion, with an unused SIMD merge source (Python
    /// `_isel_native_unsigned_to_fp`).
    fn native_unsigned_to_fp(
        &mut self,
        instruction: OperationId,
        source: ValueId,
        bits: u32,
        width: u32,
    ) -> Result<ValueId> {
        let (register, memory) = match (bits, width) {
            (32, 32) => (VCVTUSI2SSZrr, VCVTUSI2SSZrm),
            (32, 64) => (VCVTUSI2SDZrr, VCVTUSI2SDZrm),
            (64, 32) => (VCVTUSI642SSZrr, VCVTUSI642SSZrm),
            _ => (VCVTUSI642SDZrr, VCVTUSI642SDZrm),
        };
        let block = self.parent(instruction);
        let fold = Fold {
            hoist_consumer: Some(instruction),
            ..Fold::default()
        };
        let matched = self
            .match_load_address_operand(source, &fold)?
            .filter(|(load, _)| {
                let memory_bits = match matchers::generic(self.cx, *load) {
                    GenericProps::Load(l) => l.memory_bits.map_or(bits, |m| m as u32),
                    _ => bits,
                };
                memory_bits == bits
            });
        let result = if let Some((load, address)) = matched {
            let state = self.state_input(load);
            let builder = MachineBuilder::new(memory, block)
                .state(Input::Later(state))
                .reg("src1", Input::Empty);
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            let undefined = self.undef_value(CLS_VR128X, block);
            self.cx.set_operand(built.empty[0], Some(undefined));
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            built.result("dst")
        } else {
            let input = self.input_of(source);
            let built = self.build(
                MachineBuilder::new(register, block)
                    .reg("src1", Input::Empty)
                    .reg("src", input),
            )?;
            let undefined = self.undef_value(CLS_VR128X, block);
            self.cx.set_operand(built.empty[0], Some(undefined));
            built.result("dst")
        };
        if !self.policy.features.contains(FeatureVLX) {
            // Saving the whole XMM value above xmm15 needs EVEX moves with VL.
            let mut ty = self.cx.value(result).ty.clone();
            let Type::Class(class) = &mut ty else {
                unreachable!("a register class result")
            };
            class.class = CLS_VR128;
            self.cx.set_value_type(result, ty);
        }
        Ok(result)
    }
}
