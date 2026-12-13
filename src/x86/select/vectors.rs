//! Vector selection (Python's `x86/isel/_isel_vectors.py` and `x86/isel/vector.py`): 128-bit and,
//! in graphs vector legalization gave YMM pieces, 256-bit vectors.
//!
//! Selected so far: plain loads and stores, constants, packed arithmetic and logic (with the
//! folding of a load), `freeze` and `bitcast`. The other vector rules (lanes, shuffles,
//! conversions, casts, shifts, multiplies, blends and the rest) report themselves as unsupported.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::features::{
    FeatureAVX, FeatureAVX2, FeatureAVX512, FeatureBWI, FeatureSSE3, FeatureSSE41, FeatureSSSE3,
    FeatureVLX,
};
use crate::x86::gen_tables::folds::{
    aes_instruction, masked_move_forms, movmsk_intrinsic, packed_abs_form, packed_extend_forms,
    packed_minmax_form, packed_saturation_form, target_instruction, ymm_form_of, zmm_form_of,
};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
use crate::x86::vector_policy::{carryless_multiply_bits, ternary_logic_bits};

const PACKED_MEMORY_FORMS: &[(Opcode, Opcode)] = &[
    (ADDPDrr, ADDPDrm),
    (ADDPSrr, ADDPSrm),
    (ANDNPSrr, ANDNPSrm),
    (ANDPSrr, ANDPSrm),
    (DIVPDrr, DIVPDrm),
    (DIVPSrr, DIVPSrm),
    (HADDPDrr, HADDPDrm),
    (HADDPSrr, HADDPSrm),
    (HSUBPDrr, HSUBPDrm),
    (HSUBPSrr, HSUBPSrm),
    (MAXPDrr, MAXPDrm),
    (MAXPSrr, MAXPSrm),
    (MINPDrr, MINPDrm),
    (MINPSrr, MINPSrm),
    (MULPDrr, MULPDrm),
    (MULPSrr, MULPSrm),
    (ORPSrr, ORPSrm),
    (PACKSSDWrr, PACKSSDWrm),
    (PACKSSWBrr, PACKSSWBrm),
    (PACKUSDWrr, PACKUSDWrm),
    (PACKUSWBrr, PACKUSWBrm),
    (PADDBrr, PADDBrm),
    (PADDDrr, PADDDrm),
    (PADDQrr, PADDQrm),
    (PADDSBrr, PADDSBrm),
    (PADDSWrr, PADDSWrm),
    (PADDUSBrr, PADDUSBrm),
    (PADDUSWrr, PADDUSWrm),
    (PADDWrr, PADDWrm),
    (PAVGBrr, PAVGBrm),
    (PAVGWrr, PAVGWrm),
    (PCMPEQBrr, PCMPEQBrm),
    (PCMPEQDrr, PCMPEQDrm),
    (PCMPEQQrr, PCMPEQQrm),
    (PCMPEQWrr, PCMPEQWrm),
    (PCMPGTBrr, PCMPGTBrm),
    (PCMPGTDrr, PCMPGTDrm),
    (PCMPGTQrr, PCMPGTQrm),
    (PCMPGTWrr, PCMPGTWrm),
    (PHADDDrr, PHADDDrm),
    (PHADDSWrr, PHADDSWrm),
    (PHADDWrr, PHADDWrm),
    (PHSUBDrr, PHSUBDrm),
    (PHSUBSWrr, PHSUBSWrm),
    (PHSUBWrr, PHSUBWrm),
    (PMADDUBSWrr, PMADDUBSWrm),
    (PMADDWDrr, PMADDWDrm),
    (PMULDQrr, PMULDQrm),
    (PMULHRSWrr, PMULHRSWrm),
    (PMULHUWrr, PMULHUWrm),
    (PMULHWrr, PMULHWrm),
    (PMULLDrr, PMULLDrm),
    (PMULLWrr, PMULLWrm),
    (PMULUDQrr, PMULUDQrm),
    (PSADBWrr, PSADBWrm),
    (PSHUFBrr, PSHUFBrm),
    (PSIGNBrr, PSIGNBrm),
    (PSIGNDrr, PSIGNDrm),
    (PSIGNWrr, PSIGNWrm),
    (PSUBBrr, PSUBBrm),
    (PSUBDrr, PSUBDrm),
    (PSUBQrr, PSUBQrm),
    (PSUBSBrr, PSUBSBrm),
    (PSUBSWrr, PSUBSWrm),
    (PSUBUSBrr, PSUBUSBrm),
    (PSUBUSWrr, PSUBUSWrm),
    (PSUBWrr, PSUBWrm),
    (PUNPCKLDQrr, PUNPCKLDQrm),
    (SUBPDrr, SUBPDrm),
    (SUBPSrr, SUBPSrm),
    (VPERMILPDrr, VPERMILPDrm),
    (VPERMILPSrr, VPERMILPSrm),
    (VPMULLQZ128rr, VPMULLQZ128rm),
    (VPROLVDZ128rr, VPROLVDZ128rm),
    (VPROLVQZ128rr, VPROLVQZ128rm),
    (VPRORVDZ128rr, VPRORVDZ128rm),
    (VPRORVQZ128rr, VPRORVQZ128rm),
    (VPMULTISHIFTQBZ128rr, VPMULTISHIFTQBZ128rm),
    (VPSLLVDrr, VPSLLVDrm),
    (VPSLLVQrr, VPSLLVQrm),
    (VPSRAVDrr, VPSRAVDrm),
    (VPSRLVDrr, VPSRLVDrm),
    (VPSRLVQrr, VPSRLVQrm),
    (XORPSrr, XORPSrm),
];

/// The AVX/AVX2 256-bit form of a 128-bit vector instruction: VEX `V` in front, `Y` before the
/// operand kinds.
pub fn ymm_form(opcode: Opcode) -> Result<Opcode> {
    ymm_form_of(opcode).ok_or_else(|| format!("No 256-bit form of {}", opcode.name()))
}

/// The AVX-512 form of a 128-bit vector instruction on ZMM registers: `V` in front and `Z` before
/// the operand kinds, or `Z` for `Z128` in an EVEX name. Unlike the 256-bit forms of AVX2, those
/// of AVX-512 that selection takes here work on the whole register, lane by lane: vector
/// legalization gives ZMM pieces only to lane-wise operations (`zmm_operation()` in
/// `x86/vector_zmm.rs`).
pub fn zmm_form(opcode: Opcode) -> Result<Opcode> {
    zmm_form_of(opcode).ok_or_else(|| format!("No 512-bit form of {}", opcode.name()))
}

/// The lane count and element of a fixed vector type.
pub fn vector_shape(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector {
            count,
            scalable: false,
            element,
        } => Some((*count, element)),
        _ => None,
    }
}

/// The bits of a lane: 32 and 64 for float and double, the width of 8/16/32/64-bit integers,
/// 64 for pointers.
pub fn element_bits(element: &LlvmType) -> Result<u32> {
    match element {
        LlvmType::Float => Ok(32),
        LlvmType::Double => Ok(64),
        LlvmType::Half | LlvmType::BFloat => Ok(16),
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(*bits),
        LlvmType::Pointer { address_space: 0 } => Ok(64),
        other => Err(format!("Unsupported X86 vector element type: {other:?}")),
    }
}

/// The bits of a vector value: 32, 64, 128, 256 (only in the graphs vector legalization gave YMM
/// pieces) or 512 (in those it gave ZMM pieces).
pub fn vector_bits(ty: &LlvmType) -> Result<u32> {
    let (count, element) = vector_shape(ty).ok_or("not a vector")?;
    let bits = element_bits(element)? * count as u32;
    if !matches!(bits, 32 | 64 | 128 | 256 | 512) {
        return Err(format!("X86 vector requires legalization: {bits} bits"));
    }
    Ok(bits)
}

/// What the top of each lane of a truncated vector holds: copies of the sign bit (at least 1) and
/// zeros (perhaps none), which let a signed or an unsigned pack truncate without shifting first.
#[derive(Clone, Copy)]
struct TopBits {
    sign: u32,
    zero: u32,
}

impl TopBits {
    /// The same of the lanes of `width` bits that keep the low halves.
    fn halved(self, width: u32) -> Self {
        Self {
            sign: self.sign.saturating_sub(width).max(1),
            zero: self.zero.saturating_sub(width),
        }
    }
}

impl Selector<'_> {
    /// Whether `operation` works on 256-bit vectors, which only graphs vector legalization gave
    /// YMM pieces have, and none of 512 bits.
    pub fn is_ymm_operation(&self, operation: OperationId) -> bool {
        self.widest_vector(operation) == 256
    }

    /// Whether `operation` works on 512-bit vectors, which only graphs vector legalization gave
    /// ZMM pieces have.
    pub fn is_zmm_operation(&self, operation: OperationId) -> bool {
        self.widest_vector(operation) == 512
    }

    /// The bits of the widest vector of data `operation` defines or reads.
    fn widest_vector(&self, operation: OperationId) -> u64 {
        let operands = self.cx.operation(operation).operands();
        let mut values: Vec<ValueId> = self.cx.operation(operation).results().to_vec();
        let shuffle =
            GenericOp::from_id(self.cx.opcode(operation)) == Some(GenericOp::ShuffleVector);
        // The lane indices of a shuffle are no vector data.
        let count = if shuffle {
            operands.len().min(2)
        } else {
            operands.len()
        };
        values.extend(
            operands[..count]
                .iter()
                .filter_map(|&o| self.cx.operand(o).value),
        );
        values
            .into_iter()
            .filter_map(|value| {
                if self.cx.value(value).ty == Type::State {
                    return None;
                }
                let ty = matchers::value_type(self.cx, value);
                let (count, element) = vector_shape(&ty)?;
                if *element == LlvmType::Integer(1) {
                    return None;
                }
                element_bits(element)
                    .ok()
                    .map(|bits| u64::from(bits) * count)
            })
            .max()
            .unwrap_or(0)
    }

    /// The form of the 128-bit `opcode` for the registers of what is being selected: ZMM
    /// (`zmm_form()`), YMM (`ymm_form()`) or `opcode` itself (Python's `vector_form()`).
    pub fn form(&self, opcode: Opcode) -> Result<Opcode> {
        if self.zmm {
            let mut opcode = opcode;
            if !self
                .policy
                .features
                .contains(crate::x86::features::FeatureDQI)
            {
                // Floating-point names for bitwise logic require DQ at ZMM width. Their integer
                // spellings compute the same bits with only AVX-512F.
                opcode = match opcode {
                    ANDPSrr => PANDrr,
                    ANDPSrm => PANDrm,
                    ANDNPSrr => PANDNrr,
                    ANDNPSrm => PANDNrm,
                    ORPSrr => PORrr,
                    ORPSrm => PORrm,
                    XORPSrr => PXORrr,
                    XORPSrm => PXORrm,
                    other => other,
                };
            }
            zmm_form(opcode)
        } else if self.ymm {
            ymm_form(opcode)
        } else {
            Ok(opcode)
        }
    }

    pub(super) fn vector_input(&self, value: ValueId) -> Input {
        if self.is_selected(value) {
            Input::Now(value)
        } else {
            Input::Later(value)
        }
    }

    /// A vector instruction of two register operands.
    pub fn vector_binary(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        a: ValueId,
        b: ValueId,
    ) -> Result<ValueId> {
        let opcode = self.form(opcode)?;
        let (first, second) = (self.vector_input(a), self.vector_input(b));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", first)
                .reg("src2", second),
        )?;
        Ok(built.result("dst"))
    }

    // Constants.

    /// The width of the vector registers of the operation being selected.
    pub(super) fn register_bits(&self) -> u32 {
        if self.zmm {
            512
        } else if self.ymm {
            256
        } else {
            128
        }
    }

    /// 128 bits, in every 128-bit part of a YMM or ZMM register when selecting 256- or 512-bit
    /// vectors.
    pub fn bits128(&mut self, bits: u128) -> Result<ValueId> {
        let size = self.register_bits();
        self.constant_words(&[bits; 4], size)
    }

    /// Lanes of `width` bits of a whole vector register, 128, 256 or 512 bits as `ymm` and `zmm`
    /// say.
    fn lane_constant(&mut self, lanes: &[u128], width: u32) -> Result<ValueId> {
        let mut words = [0u128; 4];
        for (lane, value) in lanes.iter().enumerate() {
            let mask = if width == 128 {
                u128::MAX
            } else {
                (1u128 << width) - 1
            };
            let at = lane as u32 * width;
            words[(at / 128) as usize] |= (value & mask) << (at % 128);
        }
        let size = self.register_bits();
        self.constant_words(&words, size)
    }

    fn all_ones(&mut self) -> Result<ValueId> {
        self.bits128(u128::MAX)
    }

    fn vector_not(&mut self, block: crate::ir::BlockId, value: ValueId) -> Result<ValueId> {
        let ones = self.all_ones()?;
        self.vector_binary(block, XORPSrr, value, ones)
    }

    pub(super) fn vector_binary_imm(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        a: ValueId,
        b: ValueId,
        immediate: i128,
    ) -> Result<ValueId> {
        let opcode = self.form(opcode)?;
        let (first, second) = (self.vector_input(a), self.vector_input(b));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", first)
                .reg("src2", second)
                .imm("src3", immediate),
        )?;
        Ok(built.result("dst"))
    }

    /// `value` in every `lane`-bit lane of a 128-bit register.
    fn splat(&mut self, value: i128, lane: u32) -> Result<ValueId> {
        let mask = if lane == 128 {
            u128::MAX
        } else {
            (1u128 << lane) - 1
        };
        let bits = (0..128 / lane).fold(0u128, |bits, i| {
            bits | ((value as u128 & mask) << (lane * i))
        });
        self.bits128(bits)
    }

    /// Whether AVX-512F (with VL below ZMM width) gives native packed unsigned dword conversions.
    fn unsigned_dword_conversions(&self) -> bool {
        use crate::x86::features::{FeatureAVX512, FeatureVLX};
        self.policy.features.contains(FeatureAVX512)
            && (self.zmm || self.policy.features.contains(FeatureVLX))
    }

    /// Conversions between floating-point and integer lanes, and between float and double.
    fn vector_fp_conversion(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let result = matchers::result_value(self.cx, instruction);
        let (ty, source_type) = (
            matchers::value_type(self.cx, result),
            matchers::value_type(self.cx, source),
        );
        let (Some((count, dst)), Some((source_count, src))) =
            (vector_shape(&ty), vector_shape(&source_type))
        else {
            return Err("X86 vector conversion requires matching lane counts".into());
        };
        if count != source_count {
            return Err("X86 vector conversion requires matching lane counts".into());
        }
        vector_bits(&source_type)?;
        let block = self.parent(instruction);
        let (src, dst) = (src.clone(), dst.clone());
        let double = |t: &LlvmType| *t == LlvmType::Double;
        if op == GenericOp::Fpext && src == LlvmType::Float && double(&dst) {
            let opcode = self.form(CVTPS2PDrr)?;
            return Ok(Selected::Value(self.register_move(block, opcode, source)?));
        }
        if op == GenericOp::Fptrunc && double(&src) && dst == LlvmType::Float {
            let opcode = self.form(CVTPD2PSrr)?;
            return Ok(Selected::Value(self.register_move(block, opcode, source)?));
        }
        if matches!(op, GenericOp::Sitofp | GenericOp::Uitofp) {
            if src != LlvmType::Integer(32) || !matches!(dst, LlvmType::Float | LlvmType::Double) {
                return Err("X86 vector integer-to-float conversion requires i32 lanes".into());
            }
            let convert = self.form(if dst == LlvmType::Float {
                CVTDQ2PSrr
            } else {
                CVTDQ2PDrr
            })?;
            let nneg = crate::mir::generic::Flags::keyword_bit("nneg").expect("nneg");
            let flagged = matches!(matchers::generic(self.cx, instruction), crate::mir::GenericProps::Cast(c) if c.flags.contains(nneg));
            if op == GenericOp::Sitofp || flagged {
                return Ok(Selected::Value(self.register_move(block, convert, source)?));
            }
            if self.unsigned_dword_conversions() {
                let opcode = self.form(if dst == LlvmType::Float {
                    VCVTUDQ2PSZ128rr
                } else {
                    VCVTUDQ2PDZ128rr
                })?;
                return Ok(Selected::Value(self.register_move(block, opcode, source)?));
            }
            let (high, low, scale_bits);
            if double(&dst) {
                // Signed conversion is exact. Add 2^32 for lanes whose sign bit is set.
                high = self.vector_unary(block, PSRLDri, "src1", source, Some(31))?;
                low = source;
                scale_bits = 0x41F0_0000_0000_0000u128;
            } else {
                // Both halves convert exactly, as does high*2^16. Only the final addition rounds.
                high = self.vector_unary(block, PSRLDri, "src1", source, Some(16))?;
                let mask =
                    self.bits128(0xFFFF * (0..4).fold(0u128, |bits, i| bits | 1u128 << (i * 32)))?;
                low = self.vector_binary(block, ANDPSrr, source, mask)?;
                scale_bits = 0x4780_0000u128;
            }
            let high = self.register_move(block, convert, high)?;
            let low = self.register_move(block, convert, low)?;
            let width = element_bits(&dst)?;
            let scale_total =
                (0..count as u32).fold(0u128, |bits, i| bits | scale_bits << ((i * width) % 128));
            let scale = self.bits128(scale_total)?;
            let high = self.vector_binary(
                block,
                if dst == LlvmType::Float {
                    MULPSrr
                } else {
                    MULPDrr
                },
                high,
                scale,
            )?;
            return Ok(Selected::Value(self.vector_binary(
                block,
                if dst == LlvmType::Float {
                    ADDPSrr
                } else {
                    ADDPDrr
                },
                low,
                high,
            )?));
        }
        if matches!(op, GenericOp::Fptosi | GenericOp::Fptoui) {
            if dst != LlvmType::Integer(32) || !matches!(src, LlvmType::Float | LlvmType::Double) {
                return Err("X86 vector float-to-integer conversion requires i32 lanes".into());
            }
            if op == GenericOp::Fptosi {
                let opcode = self.form(if src == LlvmType::Float {
                    CVTTPS2DQrr
                } else {
                    CVTTPD2DQrr
                })?;
                return Ok(Selected::Value(self.register_move(block, opcode, source)?));
            }
            if self.unsigned_dword_conversions() {
                let opcode = self.form(if src == LlvmType::Float {
                    VCVTTPS2UDQZ128rr
                } else {
                    VCVTTPD2UDQZ128rr
                })?;
                return Ok(Selected::Value(self.register_move(block, opcode, source)?));
            }
            // A valid u32 result fits signed i64. SSE2 only has scalar conversion to i64, so
            // extract lanes and repack their low dwords.
            let convert = if src == LlvmType::Float {
                CVTTSS2SI64rr
            } else {
                CVTTSD2SI64rr
            };
            let mut result = self.bits128(0)?;
            for i in 0..count as u32 {
                let lane = self.shift_bytes(block, source, i * element_bits(&src)? / 8, false)?;
                let integer = self.register_move(block, convert, lane)?;
                let lane = self.register_move(block, MOV64toPQIrr, integer)?;
                let mask = self.bits128(0xFFFF_FFFF)?;
                let lane = self.vector_binary(block, ANDPSrr, lane, mask)?;
                let placed = self.shift_bytes(block, lane, i * 4, true)?;
                result = self.vector_binary(block, ORPSrr, result, placed)?;
            }
            return Ok(Selected::Value(result));
        }
        Err("Unsupported X86 vector floating-point conversion".into())
    }

    /// A vector instruction of one register operand (named `name`) and perhaps an immediate.
    pub(super) fn vector_unary(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        name: &str,
        value: ValueId,
        immediate: Option<i128>,
    ) -> Result<ValueId> {
        let opcode = self.form(opcode)?;
        let mut builder = MachineBuilder::new(opcode, block).reg(name, self.vector_input(value));
        if let Some(immediate) = immediate {
            builder = builder.imm("src2", immediate);
        }
        Ok(self.build(builder)?.result("dst"))
    }

    /// `value` with each lane's sign bit flipped, so that a signed compare orders it as unsigned;
    /// a constant flips at compile time.
    fn flip_sign(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        width: u32,
        lanes: u64,
    ) -> Result<ValueId> {
        let sign = 1u128 << (width - 1);
        if matchers::matches(self.cx, value, &[GenericOp::Constant])
            && !matchers::is_zeroinitializer(self.cx, value)
            && let Some(found) = matchers::int_lanes(self.cx, value)
            && found
                .iter()
                .all(|l| matches!(l, matchers::IntLane::Value(_)))
        {
            let flipped: Vec<u128> = found
                .iter()
                .map(|l| match l {
                    matchers::IntLane::Value(v) => v ^ sign,
                    _ => 0,
                })
                .collect();
            return self.lane_constant(&flipped, width);
        }
        let every: u128 = (0..lanes).fold(0, |bits, i| bits | sign << ((i as u32 * width) % 128));
        if matchers::is_zeroinitializer(self.cx, value) {
            return self.bits128(every);
        }
        let flip = self.bits128(every)?;
        self.vector_binary(block, XORPSrr, value, flip)
    }

    fn float_compare(
        &mut self,
        block: crate::ir::BlockId,
        predicate: Predicate,
        a: ValueId,
        b: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        let opcode = if width == 32 { CMPPSrri } else { CMPPDrri };
        match predicate {
            Predicate::FcmpTrue => return self.all_ones(),
            Predicate::FcmpFalse => return self.bits128(0),
            Predicate::Ueq | Predicate::One => {
                // Equal or unordered; ordered and unequal.
                let (first, second) = if predicate == Predicate::Ueq {
                    (Predicate::Oeq, Predicate::Uno)
                } else {
                    (Predicate::Ord, Predicate::Une)
                };
                let first = self.float_compare(block, first, a, b, width)?;
                let second = self.float_compare(block, second, a, b, width)?;
                let combine = if predicate == Predicate::Ueq {
                    ORPSrr
                } else {
                    ANDPSrr
                };
                return self.vector_binary(block, combine, first, second);
            }
            _ => {}
        }
        let (code, swap) = match predicate {
            Predicate::Oeq => (0, false),
            Predicate::Olt => (1, false),
            Predicate::Ole => (2, false),
            Predicate::Uno => (3, false),
            Predicate::Une => (4, false),
            Predicate::Uge => (5, false),
            Predicate::Ugt => (6, false),
            Predicate::Ord => (7, false),
            Predicate::Ogt => (1, true),
            Predicate::Oge => (2, true),
            Predicate::Ult => (6, true),
            Predicate::Ule => (5, true),
            other => return Err(format!("Unsupported vector fcmp predicate {other:?}")),
        };
        let (a, b) = if swap { (b, a) } else { (a, b) };
        let opcode = self.form(opcode)?;
        let (a, b) = (self.vector_input(a), self.vector_input(b));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", a)
                .reg("src2", b)
                .imm("cc", code),
        )?;
        Ok(built.result("dst"))
    }

    /// The mask of vector `icmp`/`fcmp` `compare`: each lane all ones where it holds, zeros where
    /// not, at the width of the operands' lanes.
    pub fn select_mask(&mut self, compare: OperationId) -> Result<ValueId> {
        let inputs = matchers::data_inputs(self.cx, compare);
        let (mut a, mut b) = (inputs[0], inputs[1]);
        let ty = matchers::value_type(self.cx, a);
        let bits = vector_bits(&ty)?;
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let block = self.parent(compare);
        let GenericProps::Compare(props) = matchers::generic(self.cx, compare).clone() else {
            return Err("a comparison without its predicate".into());
        };
        let predicate = props.pred;
        if bits == 512 {
            // Into a mask register, its lanes from there.
            return self.select_mask_zmm(block, compare, width);
        }
        if GenericOp::from_id(self.cx.opcode(compare)) == Some(GenericOp::Fcmp) {
            return self.float_compare(block, predicate, a, b, width);
        }
        let index = [8, 16, 32, 64]
            .iter()
            .position(|&w| w == width)
            .ok_or("lane width")?;
        let equal = [PCMPEQBrr, PCMPEQWrr, PCMPEQDrr, PCMPEQQrr][index];
        let greater = [PCMPGTBrr, PCMPGTWrr, PCMPGTDrr, PCMPGTQrr][index];
        if matches!(predicate, Predicate::Eq | Predicate::Ne) {
            let mask = match self.fold_binary_load(block, equal, a, b, true, bits)? {
                Some(Selected::Value(mask)) => mask,
                _ => self.vector_binary(block, equal, a, b)?,
            };
            return if predicate == Predicate::Eq {
                Ok(mask)
            } else {
                self.vector_not(block, mask)
            };
        }
        if matches!(
            predicate,
            Predicate::Ugt | Predicate::Uge | Predicate::Ult | Predicate::Ule
        ) {
            a = self.flip_sign(block, a, width, count)?;
            b = self.flip_sign(block, b, width, count)?;
        }
        // Greater than, the swapped operands for less than; the others negate.
        let (swap, negate) = match predicate {
            Predicate::Sgt | Predicate::Ugt => (false, false),
            Predicate::Slt | Predicate::Ult => (true, false),
            Predicate::Sge | Predicate::Uge => (true, true),
            Predicate::Sle | Predicate::Ule => (false, true),
            other => return Err(format!("Unsupported vector icmp predicate {other:?}")),
        };
        if swap {
            std::mem::swap(&mut a, &mut b);
        }
        let mask = match self.fold_binary_load(block, greater, a, b, false, bits)? {
            Some(Selected::Value(mask)) => mask,
            _ => self.vector_binary(block, greater, a, b)?,
        };
        if negate {
            self.vector_not(block, mask)
        } else {
            Ok(mask)
        }
    }

    /// Whether the lanes of the mask that are defined all come from one place.
    fn uniform_groups(taken: &[Option<bool>], size: usize) -> bool {
        taken.chunks(size).all(|group| {
            let mut seen = group.iter().flatten().copied().collect::<Vec<_>>();
            seen.dedup();
            seen.len() <= 1
        })
    }

    /// A shuffle of at most 128 bits that keeps every lane in place, as LLVM's `lowerShuffleAsBlend()`,
    /// at the widest lanes its mask moves together, undefined lanes going either way: `vpblendd`
    /// of dwords and qwords with AVX2, `blendps`/`blendpd` of floating lanes and `pblendw` of
    /// others with SSE4.1, and on SSE2 the lanes of `b` under a mask and those of `a` outside it,
    /// or-ed together. None for bytes with SSSE3 (`pshufb` does as well) and with `single`
    /// where no one instruction does it.
    fn inplace_blend(
        &mut self,
        block: crate::ir::BlockId,
        ty: &LlvmType,
        mask: &[Option<usize>],
        a: ValueId,
        b: ValueId,
        single: bool,
    ) -> Result<Option<ValueId>> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)? as usize;
        let lanes = mask.len();
        let taken: Vec<Option<bool>> = mask.iter().map(|l| l.map(|l| l >= lanes)).collect();
        let mut coarse = width;
        while coarse < 64 && Self::uniform_groups(&taken, 2 * coarse / width) {
            coarse *= 2;
        }
        let per_group = coarse / width;
        let groups: Vec<bool> = taken
            .chunks(per_group)
            .map(|c| c.iter().flatten().any(|&t| t))
            .collect();
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        let features = &self.policy.features;
        let (avx2, sse41, ssse3) = (
            features.contains(FeatureAVX2),
            features.contains(FeatureSSE41),
            features.contains(FeatureSSSE3),
        );
        if coarse >= 32 && avx2 && !floating {
            let per = coarse / 32;
            let immediate: i128 = groups
                .iter()
                .enumerate()
                .filter(|(_, t)| **t)
                .map(|(i, _)| ((1i128 << per) - 1) << (i * per))
                .sum();
            return Ok(Some(self.vector_binary_imm(
                block,
                VPBLENDDrri,
                a,
                b,
                immediate,
            )?));
        }
        if coarse >= 16 && sse41 {
            let (opcode, immediate) = if floating {
                (
                    if width == 32 { BLENDPSrri } else { BLENDPDrri },
                    taken
                        .iter()
                        .enumerate()
                        .filter(|(_, t)| **t == Some(true))
                        .map(|(i, _)| 1i128 << i)
                        .sum(),
                )
            } else {
                let per = coarse / 16;
                (
                    PBLENDWrri,
                    groups
                        .iter()
                        .enumerate()
                        .filter(|(_, t)| **t)
                        .map(|(i, _)| ((1i128 << per) - 1) << (i * per))
                        .sum(),
                )
            };
            return Ok(Some(
                self.vector_binary_imm(block, opcode, a, b, immediate)?,
            ));
        }
        if single || (coarse == 8 && ssse3) {
            return Ok(None);
        }
        let lane_mask = (1u128 << width) - 1;
        let select: u128 = taken
            .iter()
            .enumerate()
            .filter(|(_, t)| **t == Some(true))
            .map(|(i, _)| lane_mask << (i * width))
            .sum();
        let select_value = self.bits128(select)?;
        let kept = self.vector_binary(block, ANDNPSrr, select_value, a)?;
        let select_value = self.bits128(select)?;
        let moved = self.vector_binary(block, ANDPSrr, b, select_value)?;
        Ok(Some(self.vector_binary(block, ORPSrr, kept, moved)?))
    }

    /// A shuffle of four dwords from two sources where one half of the result takes a lane of
    /// each and the other half lanes of one, as LLVM's `lowerShuffleWithSHUFPS()`.
    fn two_shufps(
        &mut self,
        block: crate::ir::BlockId,
        mask: &[Option<usize>],
        choices: &[(ValueId, usize)],
    ) -> Result<Option<ValueId>> {
        let halves: Vec<Vec<(ValueId, usize)>> = [0usize, 2]
            .iter()
            .map(|&half| {
                [half, half + 1]
                    .iter()
                    .filter(|&&i| mask[i].is_some())
                    .map(|&i| choices[i])
                    .collect()
            })
            .collect();
        let mixed: Vec<usize> = (0..2)
            .filter(|&h| halves[h].len() == 2 && halves[h][0].0 != halves[h][1].0)
            .collect();
        if mixed.len() != 1 {
            return Ok(None);
        }
        let mixed_half = mixed[0];
        let other = &halves[1 - mixed_half];
        let mut sources: Vec<ValueId> = other.iter().map(|c| c.0).collect();
        sources.dedup();
        if sources.len() > 1 {
            return Ok(None);
        }
        let ((first, i), (second, j)) = (halves[mixed_half][0], halves[mixed_half][1]);
        let temporary = self.vector_binary_imm(
            block,
            SHUFPSrri,
            first,
            second,
            (i | i << 2 | j << 4 | j << 6) as i128,
        )?;
        let source = other.first().map_or(first, |c| c.0);
        let picks: Vec<usize> = (0..4)
            .map(|k| if mask[k].is_some() { choices[k].1 } else { 0 })
            .collect();
        if mixed_half == 1 {
            let immediate = picks[0] | picks[1] << 2 | 2 << 6;
            return Ok(Some(self.vector_binary_imm(
                block,
                SHUFPSrri,
                source,
                temporary,
                immediate as i128,
            )?));
        }
        let immediate = 2 << 2 | picks[2] << 4 | picks[3] << 6;
        Ok(Some(self.vector_binary_imm(
            block,
            SHUFPSrri,
            temporary,
            source,
            immediate as i128,
        )?))
    }

    /// Shuffle a scalar word and zero lanes directly from MOVD. MOVD can leave garbage in word 1
    /// of a narrow scalar's dword, but clears words 2 and above, so word 2 is selected whenever
    /// the original shuffle needs a zero, avoiding the zero extension the insertion would need.
    fn scalar_word_shuffle(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        mask: &[Option<usize>],
        choices: &[(ValueId, usize)],
    ) -> Result<Option<ValueId>> {
        let insertion = matchers::defining_op(self.cx, source).expect("an insertelement");
        let inputs = matchers::data_inputs(self.cx, insertion);
        let (seed, scalar, index) = (inputs[0], inputs[1], inputs[2]);
        if matchers::int_constant(self.cx, index).is_none_or(|i| *i != 0.into())
            || !self.zero_other_lanes(seed)
            || matchers::data_uses(self.cx, source).len() != 1
            || mask
                .iter()
                .enumerate()
                .any(|(i, lane)| lane.is_some() && i >= 4 && choices[i].1 == 0)
        {
            return Ok(None);
        }
        let value = self.register_move(block, MOVDI2PDIrr, scalar)?;
        let immediate: usize = (0..4)
            .map(|i| {
                (if i < mask.len() && mask[i].is_some() && choices[i].1 == 0 {
                    0
                } else {
                    2
                }) << (2 * i)
            })
            .sum();
        Ok(Some(self.vector_unary(
            block,
            PSHUFLWri,
            "src1",
            value,
            Some(immediate as i128),
        )?))
    }

    /// Permute one four-word half, retaining every defined lane of the other.
    fn word_shuffle(
        &mut self,
        block: crate::ir::BlockId,
        mask: &[Option<usize>],
        choices: &[(ValueId, usize)],
    ) -> Result<Option<ValueId>> {
        let defined: Vec<(usize, (ValueId, usize))> = mask
            .iter()
            .enumerate()
            .filter(|(_, l)| l.is_some())
            .map(|(i, _)| (i, choices[i]))
            .collect();
        if defined.is_empty() || mask.len() > 8 {
            return Ok(None);
        }
        let source = defined[0].1.0;
        if defined.iter().any(|(_, (value, _))| *value != source) {
            return Ok(None);
        }
        if matchers::matches(self.cx, source, &[GenericOp::InsertElement])
            && let Some(built) = self.scalar_word_shuffle(block, source, mask, choices)?
        {
            return Ok(Some(built));
        }
        for (start, opcode) in [(0usize, PSHUFLWri), (4, PSHUFHWri)] {
            if start > 0 && mask.len() != 8 {
                continue;
            }
            let fits = defined.iter().all(|&(i, (_, lane))| {
                if (start..start + 4).contains(&i) {
                    (start..start + 4).contains(&lane)
                } else {
                    lane == i
                }
            });
            if !fits {
                continue;
            }
            let immediate: usize = (start..start + 4)
                .map(|i| {
                    (if i < mask.len() && mask[i].is_some() {
                        choices[i].1 - start
                    } else {
                        i - start
                    }) << (2 * (i - start))
                })
                .sum();
            return Ok(Some(self.vector_unary(
                block,
                opcode,
                "src1",
                source,
                Some(immediate as i128),
            )?));
        }
        Ok(None)
    }

    /// Any shuffle with SSSE3: a `pshufb` of each source with a constant that picks its bytes and
    /// zeroes the others (bit 7), or-ed together.
    fn byte_shuffle(
        &mut self,
        block: crate::ir::BlockId,
        mask: &[Option<usize>],
        choices: &[(ValueId, usize)],
        width: u32,
        a: ValueId,
        b: ValueId,
    ) -> Result<ValueId> {
        let size = (width / 8) as usize;
        let mut picks: Vec<(ValueId, Vec<u8>)> = vec![(a, vec![0x80; 16])];
        if b != a {
            picks.push((b, vec![0x80; 16]));
        }
        for (i, &(source, lane)) in choices.iter().enumerate() {
            if mask[i].is_none() {
                continue;
            }
            let entry = picks
                .iter_mut()
                .find(|(s, _)| *s == source)
                .expect("a source");
            for k in 0..size {
                entry.1[i * size + k] = (lane * size + k) as u8;
            }
        }
        let mut result: Option<ValueId> = None;
        for (source, selection) in picks {
            if selection.iter().all(|&byte| byte == 0x80) {
                continue;
            }
            let bits = selection
                .iter()
                .enumerate()
                .fold(0u128, |bits, (i, &byte)| bits | u128::from(byte) << (8 * i));
            let constant = self.bits128(bits)?;
            let part = self.vector_binary(block, PSHUFBrr, source, constant)?;
            result = Some(match result {
                None => part,
                Some(previous) => self.vector_binary(block, ORPSrr, previous, part)?,
            });
        }
        match result {
            Some(result) => Ok(result),
            None => self.bits128(0),
        }
    }

    /// The scalar load that a shuffle repeats: a load inserted into lane zero and repeated.
    pub(super) fn splat_load(&self, shuffle: OperationId) -> Option<OperationId> {
        if GenericOp::from_id(self.cx.opcode(shuffle)) != Some(GenericOp::ShuffleVector) {
            return None;
        }
        let first = matchers::data_inputs(self.cx, shuffle)[0];
        if !matchers::matches(self.cx, first, &[GenericOp::InsertElement]) {
            return None;
        }
        let insert = matchers::defining_op(self.cx, first)?;
        let parts = matchers::data_inputs(self.cx, insert);
        let (vector, scalar, position) = (parts[0], parts[1], parts[2]);
        let result = matchers::result_value(self.cx, shuffle);
        let mask = matchers::vector_mask(self.cx, result)?;
        if !matchers::is_undef_or_poison(self.cx, vector)
            || matchers::int_constant(self.cx, position)
                .is_none_or(|c| *c != num_bigint::BigInt::from(0))
            || !mask.contains(&Some(0))
            || mask.iter().any(|&l| !matches!(l, Some(0) | None))
            || !matchers::matches(self.cx, scalar, &[GenericOp::Load])
        {
            return None;
        }
        matchers::defining_op(self.cx, scalar)
    }

    /// Supported floating splats of one ordinary scalar read: selected together at the load.
    pub(super) fn load_splats(&self, load: OperationId) -> Vec<OperationId> {
        let result = matchers::result_value(self.cx, load);
        let ty = matchers::value_type(self.cx, result);
        let volatile_or_atomic = match matchers::generic(self.cx, load) {
            crate::mir::GenericProps::Load(l) => l.volatile || l.ordering.is_some(),
            _ => true,
        };
        if !matches!(ty, LlvmType::Float | LlvmType::Double) || volatile_or_atomic {
            return Vec::new();
        }
        let mut splats: Vec<OperationId> = Vec::new();
        for &use_ in self.cx.value(result).uses() {
            let crate::ir::OperandOwner::Operation(insert) = self.cx.operand(use_).owner else {
                continue;
            };
            if GenericOp::from_id(self.cx.opcode(insert)) != Some(GenericOp::InsertElement) {
                continue;
            }
            let inserted = matchers::result_value(self.cx, insert);
            for &reader in self.cx.value(inserted).uses() {
                let crate::ir::OperandOwner::Operation(shuffle) = self.cx.operand(reader).owner
                else {
                    continue;
                };
                if self.splat_load(shuffle) != Some(load) {
                    continue;
                }
                let shuffled = matchers::result_value(self.cx, shuffle);
                if self.cx.value(shuffled).uses().is_empty() {
                    continue;
                }
                let result_type = matchers::value_type(self.cx, shuffled);
                let Ok(bits) = vector_bits(&result_type) else {
                    continue;
                };
                let Some((_, lane)) = vector_shape(&result_type) else {
                    continue;
                };
                let Ok(lane_bits) = element_bits(lane) else {
                    continue;
                };
                if bits <= lane_bits || !matches!(bits, 64 | 128 | 256) {
                    continue;
                }
                let features = &self.policy.features;
                let supported = if ty == LlvmType::Double && bits <= 128 {
                    features.contains(FeatureSSE3)
                } else {
                    features.contains(FeatureAVX)
                };
                if supported && !splats.contains(&shuffle) {
                    splats.push(shuffle);
                }
            }
        }
        let wide_here = splats.iter().any(|&s| {
            self.cx.operation(s).block == self.cx.operation(load).block
                && vector_bits(&matchers::value_type(
                    self.cx,
                    matchers::result_value(self.cx, s),
                ))
                .ok()
                    == Some(256)
        });
        if !wide_here {
            splats.retain(|&s| {
                vector_bits(&matchers::value_type(
                    self.cx,
                    matchers::result_value(self.cx, s),
                ))
                .is_ok_and(|b| b <= 128)
            });
        }
        splats
    }

    /// Select the widest demanded splat at the scalar load's state position.
    pub(super) fn select_splat_load(
        &mut self,
        load: OperationId,
        address: &super::address::AddressMatch,
    ) -> Result<Option<(ValueId, ValueId)>> {
        let splats = self.load_splats(load);
        if splats.is_empty() {
            return Ok(None);
        }
        let wide = splats.iter().any(|&s| {
            vector_bits(&matchers::value_type(
                self.cx,
                matchers::result_value(self.cx, s),
            ))
            .ok()
                == Some(256)
        });
        let double = matchers::value_type(self.cx, matchers::result_value(self.cx, load))
            == LlvmType::Double;
        let opcode = match (wide, double) {
            (true, true) => VBROADCASTSDYrm,
            (true, false) => VBROADCASTSSYrm,
            (false, true) => MOVDDUPrm,
            (false, false) => VBROADCASTSSrm,
        };
        let block = self.parent(load);
        let state_input = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block).state(Input::Later(state_input));
        let builder = self.with_address(builder, "src", address, false)?;
        let built = self.build(builder)?;
        let (state, value) = (
            built.state().expect("the load's state"),
            built.result("dst"),
        );
        let low = if wide {
            self.extract_half(block, value, false)?
        } else {
            value
        };
        self.map_state(load, Selected::Value(state));
        let loaded = matchers::result_value(self.cx, load);
        self.map_value(loaded, low);
        for shuffle in splats {
            let shuffled = matchers::result_value(self.cx, shuffle);
            let bits = vector_bits(&matchers::value_type(self.cx, shuffled))?;
            self.map_value(shuffled, if bits == 256 { value } else { low });
        }
        Ok(Some((state, low)))
    }

    fn vector_shuffle(&mut self, instruction: OperationId) -> Result<Selected> {
        // A splat of a scalar load is selected with the load.
        if let Some(load) = self.splat_load(instruction)
            && self.load_splats(load).contains(&instruction)
        {
            let loaded = matchers::result_value(self.cx, load);
            if !self.value_map.contains_key(&loaded) {
                self.select_load(load)?;
            }
            let shuffled = matchers::result_value(self.cx, instruction);
            if let Some(&selected) = self.value_map.get(&shuffled) {
                return Ok(Selected::Value(selected));
            }
        }
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (a, b) = (inputs[0], inputs[1]);
        let ty = matchers::value_type(self.cx, a);
        let bits = vector_bits(&ty)?;
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let count = count as usize;
        let width = element_bits(element)?;
        let result = matchers::result_value(self.cx, instruction);
        let mask =
            matchers::vector_mask(self.cx, result).ok_or("a shuffle without a constant mask")?;
        let block = self.parent(instruction);
        if self.zmm {
            return self.zmm_shuffle(block, instruction, a, b, &mask);
        }
        if self.ymm || bits == 256 {
            return self.ymm_shuffle(block, a, b, &mask);
        }
        let choices: Vec<(ValueId, usize)> = mask
            .iter()
            .map(|lane| {
                let i = lane.unwrap_or(0);
                (if i < count { a } else { b }, i % count)
            })
            .collect();
        let defined: Vec<(usize, (ValueId, usize))> = choices
            .iter()
            .enumerate()
            .filter(|(i, _)| mask[*i].is_some())
            .map(|(i, c)| (i, *c))
            .collect();
        let result_bits = width as usize * mask.len();
        // Contiguous lanes of one source: shift them down. Lanes above the result's width are
        // unspecified, so nothing needs clearing.
        if let Some(&(first_index, (first_source, first_lane))) = defined.first()
            && defined.iter().all(|&(i, (source, lane))| {
                source == first_source
                    && lane as i64 - i as i64 == first_lane as i64 - first_index as i64
            })
        {
            let first = first_lane as i64 - first_index as i64;
            // A piece widened to its neighbor's lanes stays in its register: only its defined
            // lanes need to lie within it.
            if first >= 0
                && (first as usize + mask.len() <= count
                    || (first == 0 && defined.last().expect("a lane").0 < count))
            {
                let moved =
                    self.shift_bytes(block, first_source, first as u32 * width / 8, false)?;
                return Ok(self.selected_or_forward(moved));
            }
        }
        if result_bits <= 128
            && mask.len() == count
            && mask
                .iter()
                .enumerate()
                .all(|(i, l)| l.is_none_or(|l| l % mask.len() == i))
        {
            // One blend instruction, where the target has one, before the shuffles that would
            // take as many or more.
            if let Some(blended) = self.inplace_blend(block, &ty, &mask, a, b, true)? {
                return Ok(Selected::Value(blended));
            }
        }
        // Two halves put together: an unpack of their low qwords or dwords.
        let half = mask.len() / 2;
        if matches!(result_bits, 64 | 128)
            && mask.len() == 2 * half
            && (0..half).all(|i| mask[i].is_none() || choices[i] == (a, i))
            && (0..half).all(|i| mask[half + i].is_none() || choices[half + i] == (b, i))
        {
            if result_bits == 128 {
                // Two packed truncations of XMM registers, one pack of both.
                let (left, right) = (self.packed_truncation(a)?, self.packed_truncation(b)?);
                if let (Some((left_source, left_pack)), Some((right_source, right_pack))) =
                    (left, right)
                    && left_pack == right_pack
                    && vector_bits(&matchers::value_type(self.cx, left_source))? == 128
                    && vector_bits(&matchers::value_type(self.cx, right_source))? == 128
                {
                    return Ok(Selected::Value(self.vector_binary(
                        block,
                        left_pack,
                        left_source,
                        right_source,
                    )?));
                }
            }
            let unpack = if result_bits == 128 {
                PUNPCKLQDQrr
            } else {
                PUNPCKLDQrr
            };
            return Ok(Selected::Value(self.vector_binary(block, unpack, a, b)?));
        }
        if width == 64 && choices.len() == 2 {
            let ((first, i), (second, j)) = (choices[0], choices[1]);
            if first == second && i == 0 && j == 0 && self.policy.features.contains(FeatureSSE3) {
                // Unlike SHUFPD, not tied to an input that may live on.
                return Ok(Selected::Value(
                    self.vector_unary(block, MOVDDUPrr, "src", first, None)?,
                ));
            }
            return Ok(Selected::Value(self.vector_binary_imm(
                block,
                SHUFPDrri,
                first,
                second,
                (i | j << 1) as i128,
            )?));
        }
        if width == 32 && choices.len() == 4 {
            let immediate: usize = choices
                .iter()
                .enumerate()
                .map(|(i, &(_, lane))| lane << (i * 2))
                .sum();
            if choices.iter().all(|c| c.0 == choices[0].0) {
                return Ok(Selected::Value(self.vector_unary(
                    block,
                    PSHUFDri,
                    "src1",
                    choices[0].0,
                    Some(immediate as i128),
                )?));
            }
            if choices[0].0 == choices[1].0 && choices[2].0 == choices[3].0 {
                return Ok(Selected::Value(self.vector_binary_imm(
                    block,
                    SHUFPSrri,
                    choices[0].0,
                    choices[2].0,
                    immediate as i128,
                )?));
            }
            if let Some(shuffled) = self.two_shufps(block, &mask, &choices)? {
                return Ok(Selected::Value(shuffled));
            }
        }
        if width == 16
            && let Some(shuffled) = self.word_shuffle(block, &mask, &choices)?
        {
            return Ok(Selected::Value(shuffled));
        }
        let lanes = mask.len();
        let in_place = result_bits <= 128
            && lanes == count
            && mask
                .iter()
                .enumerate()
                .all(|(i, l)| l.is_none_or(|l| l % lanes == i));
        if in_place && let Some(blended) = self.inplace_blend(block, &ty, &mask, a, b, false)? {
            return Ok(Selected::Value(blended));
        }
        // Interleaving the low or high halves of two sources: an unpack.
        if result_bits == 128 && lanes == count && 2 * bits == 256 {
            for (high, unpacks) in [
                (false, [PUNPCKLBWrr, PUNPCKLWDrr, PUNPCKLDQrr, PUNPCKLQDQrr]),
                (true, [PUNPCKHBWrr, PUNPCKHWDrr, PUNPCKHDQrr, PUNPCKHQDQrr]),
            ] {
                let base = if high { lanes / 2 } else { 0 };
                if (0..lanes).all(|i| {
                    mask[i].is_none()
                        || choices[i] == (if i % 2 == 0 { a } else { b }, base + i / 2)
                }) {
                    let index = [8, 16, 32, 64]
                        .iter()
                        .position(|&w| w == width)
                        .ok_or("lane width")?;
                    return Ok(Selected::Value(self.vector_binary(
                        block,
                        unpacks[index],
                        a,
                        b,
                    )?));
                }
            }
        }
        if self.policy.features.contains(FeatureSSSE3) {
            return Ok(Selected::Value(
                self.byte_shuffle(block, &mask, &choices, width, a, b)?,
            ));
        }
        // Byte shifts and masks cover the remaining fixed permutations on SSE2.
        let mut result = self.bits128(0)?;
        let lane_mask = self.bits128((1u128 << width) - 1)?;
        for (i, &(source, lane)) in choices.iter().enumerate() {
            if mask[i].is_none() {
                continue;
            }
            let low = self.shift_bytes(block, source, lane as u32 * width / 8, false)?;
            let low = self.vector_binary(block, ANDPSrr, low, lane_mask)?;
            let placed = self.shift_bytes(block, low, i as u32 * width / 8, true)?;
            result = self.vector_binary(block, ORPSrr, result, placed)?;
        }
        Ok(Selected::Value(result))
    }

    /// The source of a truncation to half the lane width that a signed pack does exactly, and
    /// the pack: lanes whose sign fills more than their top half. Two such truncations put
    /// together are one pack of both sources.
    pub(super) fn packed_truncation(
        &mut self,
        value: ValueId,
    ) -> Result<Option<(ValueId, Opcode)>> {
        let Some(instruction) = matchers::defining_op(self.cx, value) else {
            return Ok(None);
        };
        if GenericOp::from_id(self.cx.opcode(instruction)) != Some(GenericOp::Trunc) {
            return Ok(None);
        }
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let (src, dst) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, value),
        );
        let (
            Some((src_count, LlvmType::Integer(src_width))),
            Some((dst_count, LlvmType::Integer(dst_width))),
        ) = (vector_shape(&src), vector_shape(&dst))
        else {
            return Ok(None);
        };
        if src_count != dst_count || *src_width != 2 * *dst_width {
            return Ok(None);
        }
        if *src_width == 32
            && let Some(clamped) = self.signed_pack_source(instruction)
        {
            return Ok(Some((clamped, PACKSSDWrr)));
        }
        let (pack, needed) = match src_width {
            64 => (PACKSSDWrr, 48),
            32 => (PACKSSDWrr, 16),
            16 => (PACKSSWBrr, 8),
            _ => return Ok(None),
        };
        if crate::isel::generic_analysis::known_bits::value_num_sign_bits(
            self.cx,
            Some(self.source),
            source,
            0,
        ) <= needed
        {
            return Ok(None);
        }
        Ok(Some((source, pack)))
    }

    /// The flags of `ptest` whose ZF says whether `value`, an or-reduction of an integer vector in
    /// one XMM or YMM register, is zero. The vector's `and`, which nothing else reads, is tested
    /// without computing it. None for any other value, or without SSE4.1.
    pub(super) fn zero_test_flags(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
    ) -> Result<Option<ValueId>> {
        if let Some(flags) = self.mask_test_flags(block, value)? {
            return Ok(Some(flags));
        }
        if !self.policy.features.contains(FeatureSSE41)
            || !matchers::matches(self.cx, value, &[GenericOp::BuiltinCall])
        {
            return Ok(None);
        }
        let call = matchers::defining_op(self.cx, value).expect("a call");
        if !matchers::callee_name(self.cx, call)
            .is_some_and(|n| n.starts_with("llvm.vector.reduce.or."))
        {
            return Ok(None);
        }
        let vector = matchers::call_arguments(self.cx, call)[0];
        let ty = matchers::value_type(self.cx, vector);
        let Some((count, element)) = vector_shape(&ty) else {
            return Ok(None);
        };
        let Ok(width) = element_bits(element) else {
            return Ok(None);
        };
        let bits = u64::from(width) * count;
        if !matches!(bits, 128 | 256) {
            return Ok(None);
        }
        let (mut first, mut second) = (vector, vector);
        if matchers::matches(self.cx, vector, &[GenericOp::And])
            && self.cx.value(vector).uses().len() == 1
            && self.cx.value_block(vector) == self.cx.value_block(value)
            && !self.value_map.contains_key(&vector)
        {
            let and = matchers::defining_op(self.cx, vector).expect("an and");
            let inputs = matchers::data_inputs(self.cx, and);
            first = inputs[0];
            second = inputs[1];
        }
        let opcode = if bits == 256 {
            ymm_form(PTESTrr)?
        } else {
            PTESTrr
        };
        let (a, b) = (self.vector_input(first), self.vector_input(second));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", a)
                .reg("src2", b),
        )?;
        Ok(Some(built.result("eflags")))
    }

    /// The registers of a call's vector arguments are selected by their instruction.
    /// The value of the intrinsic `name` on vectors, or none when it is not one of this module's.
    pub(super) fn vector_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<Option<ValueId>> {
        let arguments = matchers::call_arguments(self.cx, call);
        let block = self.parent(call);
        let result = matchers::result_value(self.cx, call);
        let return_type = matchers::value_type(self.cx, result);
        let outer = (self.ymm, self.zmm);
        self.ymm = self.is_ymm_operation(call);
        self.zmm = self.is_zmm_operation(call);
        let selected = if crate::x86::simd_intrinsics::simd_intrinsic(name).is_some() {
            self.select_simd_intrinsic(call, name).map(Some)
        } else {
            self.vector_intrinsic_inner(call, name, &arguments, block, &return_type)
        };
        (self.ymm, self.zmm) = outer;
        selected
    }

    fn vector_intrinsic_inner(
        &mut self,
        call: OperationId,
        name: &str,
        arguments: &[ValueId],
        block: crate::ir::BlockId,
        return_type: &LlvmType,
    ) -> Result<Option<ValueId>> {
        let features = self.policy.features.clone();
        if let Some(lanes) = match name {
            "llvm.x86.sse2.pmadd.wd" => Some(4u64),
            "llvm.x86.avx2.pmadd.wd" => Some(8),
            "llvm.x86.avx512.pmaddw.d.512" => Some(16),
            _ => None,
        } {
            let word = LlvmType::Vector {
                count: lanes * 2,
                scalable: false,
                element: Box::new(LlvmType::Integer(16)),
            };
            let dword = LlvmType::Vector {
                count: lanes,
                scalable: false,
                element: Box::new(LlvmType::Integer(32)),
            };
            if *return_type != dword
                || arguments.len() != 2
                || arguments
                    .iter()
                    .any(|&a| matchers::value_type(self.cx, a) != word)
                || (lanes == 8 && !features.contains(FeatureAVX2))
                || (lanes == 16 && !features.contains(crate::x86::features::FeatureBWI))
            {
                return Err(format!("Invalid or unsupported vector intrinsic: {name}"));
            }
            if let Some(Selected::Value(folded)) =
                self.fold_binary_load(block, PMADDWDrr, arguments[0], arguments[1], true, 128)?
            {
                return Ok(Some(folded));
            }
            return Ok(Some(self.vector_binary(
                block,
                PMADDWDrr,
                arguments[0],
                arguments[1],
            )?));
        }
        if crate::x86::vector_masks::mask_bits(name).is_some() {
            return Ok(Some(self.mask_bits(call, name)?));
        }
        if crate::x86::vector_masks::mask_lanes(name).is_some() {
            return Ok(Some(self.mask_lanes_intrinsic(call, name)?));
        }
        if let Some((opcode, bits)) = target_instruction(name) {
            if vector_bits(return_type).ok() != Some(bits)
                || arguments
                    .iter()
                    .any(|&a| matchers::value_type(self.cx, a) != *return_type)
                || (bits == 256 && !features.contains(FeatureAVX2))
            {
                return Err(format!("Invalid or unsupported vector intrinsic: {name}"));
            }
            if opcode != PBLENDVBrr0 {
                return Ok(Some(self.vector_binary(
                    block,
                    opcode,
                    arguments[0],
                    arguments[1],
                )?));
            }
            let (a, b, mask) = (arguments[0], arguments[1], arguments[2]);
            let built = if features.contains(FeatureAVX) {
                let opcode = self.form(VPBLENDVBrrr)?;
                let (a, b, mask) = (
                    self.vector_input(a),
                    self.vector_input(b),
                    self.vector_input(mask),
                );
                self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", a)
                        .reg("src2", b)
                        .reg("src3", mask),
                )?
            } else {
                let (mask, a, b) = (
                    self.vector_input(mask),
                    self.vector_input(a),
                    self.vector_input(b),
                );
                self.build(
                    MachineBuilder::new(PBLENDVBrr0, block)
                        .reg("xmm0", mask)
                        .reg("src1", a)
                        .reg("src2", b),
                )?
            };
            return Ok(Some(built.result("dst")));
        }
        if let Some(bits) = carryless_multiply_bits(name) {
            return Ok(Some(self.carryless_multiply(
                call,
                name,
                arguments,
                block,
                return_type,
                bits,
            )?));
        }
        if let Some(forms) = aes_instruction(name) {
            return Ok(Some(self.aes(
                call,
                name,
                arguments,
                block,
                return_type,
                forms,
            )?));
        }
        if let Some(bits) = ternary_logic_bits(name) {
            return Ok(Some(self.ternary_logic_intrinsic(
                call,
                name,
                arguments,
                block,
                return_type,
                bits,
            )?));
        }
        if let Some(opcode) = movmsk_intrinsic(name) {
            // The sign bits of the lanes, in a 32-bit register.
            return Ok(Some(self.register_move(block, opcode, arguments[0])?));
        }
        for base in ["add", "xor", "and", "or"] {
            if name.starts_with(&format!("llvm.vector.reduce.{base}.")) {
                return self.integer_reduce(call, name, base, arguments).map(Some);
            }
        }
        let LlvmType::Vector { count, element, .. } = return_type else {
            return Ok(None);
        };
        vector_bits(return_type)?;
        let width = element_bits(element)?;
        let integer = matches!(**element, LlvmType::Integer(_));
        let kind = name.strip_prefix("llvm.").unwrap_or(name);
        if integer && kind.starts_with("bitreverse.") {
            return Ok(Some(self.reverse_bits(block, arguments[0], width)?));
        }
        let first_part = kind.split('.').next().unwrap_or("");
        if integer && matches!(first_part, "ctpop" | "ctlz" | "cttz") {
            if name != format!("llvm.{first_part}.v{count}i{width}")
                || !matches!(width, 8 | 16 | 32 | 64)
                || arguments.len() != if first_part == "ctpop" { 1 } else { 2 }
                || matchers::value_type(self.cx, arguments[0]) != *return_type
            {
                return Err(format!("Invalid vector bit count {name}"));
            }
            return Ok(Some(self.vector_bit_count(
                block,
                first_part,
                arguments[0],
                width,
            )?));
        }
        if integer && matches!(first_part, "fshl" | "fshr") {
            if name != format!("llvm.{first_part}.v{count}i{width}")
                || arguments.len() != 3
                || arguments
                    .iter()
                    .any(|&a| matchers::value_type(self.cx, a) != *return_type)
            {
                return Err(format!("Invalid vector funnel shift {name}"));
            }
            return self.vector_funnel_shift(call, first_part, return_type, arguments);
        }
        if integer && first_part == "abs" {
            let available =
                (width == 64 && features.contains(FeatureAVX512) && features.contains(FeatureVLX))
                    || (matches!(width, 8 | 16 | 32) && features.contains(FeatureSSSE3));
            let opcode = if available {
                packed_abs_form(width)
            } else {
                None
            };
            let Some(opcode) = opcode else {
                return Ok(None);
            };
            let source = if opcode == VPABSQZ128rr {
                "src1"
            } else {
                "src"
            };
            return Ok(Some(self.vector_unary(
                block,
                opcode,
                source,
                arguments[0],
                None,
            )?));
        }
        if integer {
            let kind = kind.rsplit_once('.').map_or(kind, |(k, _)| k);
            let saturating = matches!(kind, "sadd.sat" | "uadd.sat" | "ssub.sat" | "usub.sat")
                && matches!(width, 8 | 16);
            let opcode = if saturating {
                packed_saturation_form(kind, width)
            } else if matches!(kind, "smin" | "smax" | "umin" | "umax")
                && matches!(width, 8 | 16 | 32)
            {
                let signed = kind.starts_with('s');
                let available = (signed, width) == (true, 16)
                    || (!signed && width == 8)
                    || features.contains(FeatureSSE41);
                if available {
                    packed_minmax_form(kind, width)
                } else {
                    None
                }
            } else {
                None
            };
            let Some(opcode) = opcode else {
                return Ok(None);
            };
            if name != format!("llvm.{kind}.v{count}i{width}") || arguments.len() != 2 {
                return Err(format!("Invalid vector intrinsic: {name}"));
            }
            if saturating {
                let commutative = &kind[1..4] == "add";
                if let Some(Selected::Value(folded)) = self.fold_binary_load(
                    block,
                    opcode,
                    arguments[0],
                    arguments[1],
                    commutative,
                    vector_bits(return_type)?,
                )? {
                    return Ok(Some(folded));
                }
            }
            return Ok(Some(self.vector_binary(
                block,
                opcode,
                arguments[0],
                arguments[1],
            )?));
        }
        if !matches!(**element, LlvmType::Float | LlvmType::Double) {
            return Ok(None);
        }
        let suffix = format!("v{count}f{width}");
        let base = kind.strip_suffix(&format!(".{suffix}")).unwrap_or(kind);
        let rounding = if features.contains(FeatureSSE41) {
            match base {
                "roundeven" => Some(0x8),
                "floor" => Some(0x9),
                "ceil" => Some(0xA),
                "trunc" => Some(0xB),
                "rint" => Some(0x4),
                "nearbyint" => Some(0xC),
                _ => None,
            }
        } else {
            None
        };
        if name != format!("llvm.{base}.{suffix}")
            || (!matches!(base, "sqrt" | "fabs") && rounding.is_none())
        {
            return Ok(None);
        }
        if arguments.len() != 1 || matchers::value_type(self.cx, arguments[0]) != *return_type {
            return Err(format!("Invalid vector intrinsic: {name}"));
        }
        if base == "fabs" {
            return Ok(Some(self.sign(block, arguments[0], true)?));
        }
        if base == "sqrt" {
            let opcode = if width == 32 { SQRTPSr } else { SQRTPDr };
            return Ok(Some(self.vector_unary(
                block,
                opcode,
                "src",
                arguments[0],
                None,
            )?));
        }
        if let Some(immediate) = rounding {
            // `roundps`/`roundpd` reading its whole source from memory, as LLVM folds it. The
            // scalar forms are not folded: their memory form writes only the low lane.
            if vector_bits(return_type)? >= 128 {
                let fold = Fold {
                    hoist_consumer: Some(call),
                    ..Fold::default()
                };
                if let Some((load, address)) =
                    self.foldable_vector_load_with(arguments[0], &fold)?
                {
                    let opcode = self.form(if width == 32 { ROUNDPSmi } else { ROUNDPDmi })?;
                    let state = self.state_input(load);
                    let builder = MachineBuilder::new(opcode, block)
                        .state(Input::Later(state))
                        .imm("src2", immediate);
                    let builder = self.with_address(builder, "src1", &address, false)?;
                    let built = self.build(builder)?;
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                    return Ok(Some(built.result("dst")));
                }
            }
            let opcode = if width == 32 { ROUNDPSri } else { ROUNDPDri };
            return Ok(Some(self.vector_unary(
                block,
                opcode,
                "src1",
                arguments[0],
                Some(immediate),
            )?));
        }
        unreachable!("a rounding")
    }

    /// `value` with its sign bits flipped, or with them cleared (`absolute`).
    fn sign(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        absolute: bool,
    ) -> Result<ValueId> {
        let ty = matchers::value_type(self.cx, value);
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let lane = if absolute {
            (1u128 << (width - 1)) - 1
        } else {
            1u128 << (width - 1)
        };
        let bits = (0..count as u32).fold(0u128, |bits, i| bits | lane << ((i * width) % 128));
        let mask = self.bits128(bits)?;
        self.vector_binary(block, if absolute { ANDPSrr } else { XORPSrr }, value, mask)
    }

    /// `opcode` of the two 128-bit halves of the 256-bit `value`: the upper one by
    /// `vextracti128`, the lower one read in place.
    /// Whether AVX-512VL truncates the lanes of an XMM or YMM `source_type` to `target_width`
    /// bits in one `vpmov*`, as LLVM's `LowerTRUNCATE()` does with VLX: words only with BWI, and
    /// not the qwords of an XMM register to dwords, which one shuffle keeps.
    fn truncates_natively(&self, source_type: &LlvmType, target_width: u32) -> Result<bool> {
        let features = &self.policy.features;
        let (_, element) = vector_shape(source_type).ok_or("not a vector")?;
        let width = element_bits(element)?;
        if !features.contains(FeatureAVX512)
            || !features.contains(FeatureVLX)
            || (width == 16 && !features.contains(FeatureBWI))
        {
            return Ok(false);
        }
        Ok(vector_bits(source_type)? == 256 || (width, target_width) != (64, 32))
    }

    /// A truncation by one AVX-512VL `vpmov*` (`truncates_natively()`), which keeps the low bits
    /// of each lane and zeroes the rest of the XMM register, of a YMM source as its 256-bit form.
    fn truncate_vlx(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        width: u32,
        target_width: u32,
    ) -> Result<ValueId> {
        let opcode = match (width, target_width) {
            (16, 8) => VPMOVWBZ128rr,
            (32, 8) => VPMOVDBZ128rr,
            (32, 16) => VPMOVDWZ128rr,
            (64, 8) => VPMOVQBZ128rr,
            (64, 16) => VPMOVQWZ128rr,
            (64, 32) => VPMOVQDZ128rr,
            _ => return Err("Unsupported truncation".into()),
        };
        self.vector_unary(block, opcode, "src", source, None)
    }

    /// Keep each word's low byte without rounding or saturation (Python's
    /// `_truncate_words_to_bytes`).
    fn truncate_words_to_bytes(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
    ) -> Result<ValueId> {
        let features = &self.policy.features;
        if features.contains(FeatureAVX512)
            && features.contains(FeatureBWI)
            && features.contains(FeatureVLX)
        {
            return self.vector_unary(block, VPMOVWBZ128rr, "src", source, None);
        }
        // PSHUFB picks the low bytes in each 128-bit half. The high eight output bytes of each
        // half are zero, and only the low ones are used.
        let pattern = (0..16u32).fold(0u128, |bits, i| {
            bits | (if i < 8 { u128::from(2 * i) } else { 0x80 }) << (8 * i)
        });
        let pattern = self.bits128(pattern)?;
        let shuffled = self.vector_binary(block, PSHUFBrr, source, pattern)?;
        if self.ymm {
            return self.fold_halves(block, PUNPCKLQDQrr, shuffled);
        }
        Ok(shuffled)
    }

    pub(super) fn fold_halves(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: ValueId,
    ) -> Result<ValueId> {
        let high = self.extract_half(block, value, true)?;
        let input = self.vector_input(value);
        let combine = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", input)
                .reg("src2", Input::Now(high)),
        )?;
        self.low_half(combine.op, 0);
        Ok(combine.result("dst"))
    }

    /// `llvm.vector.reduce.{add,xor,and,or}` of a 128-bit integer vector: the halves folded onto
    /// each other, then the lowest lane moved to a general register.
    fn integer_reduce(
        &mut self,
        call: OperationId,
        name: &str,
        base: &str,
        arguments: &[ValueId],
    ) -> Result<ValueId> {
        let source = *arguments
            .first()
            .ok_or_else(|| format!("Invalid vector reduction: {name}"))?;
        let ty = matchers::value_type(self.cx, source);
        let Some((count, LlvmType::Integer(_))) = vector_shape(&ty) else {
            return Err(format!("Invalid vector reduction: {name}"));
        };
        let width = element_bits(vector_shape(&ty).expect("a vector").1)?;
        let opcode = match base {
            "add" => [PADDBrr, PADDWrr, PADDDrr, PADDQrr][[8, 16, 32, 64]
                .iter()
                .position(|&w| w == width)
                .ok_or("lane width")?],
            "xor" => XORPSrr,
            "and" => ANDPSrr,
            _ => ORPSrr,
        };
        let block = self.parent(call);
        let mut result = source;
        let mut lanes = count;
        let bits = vector_bits(&ty)?;
        if bits == 512 {
            // The upper 256 bits onto the lower ones, then as for 256 bits.
            let high = self.extract_zmm_half(block, source, true)?;
            let low = self.extract_zmm_half(block, source, false)?;
            (self.zmm, self.ymm) = (false, true);
            result = self.vector_binary(block, opcode, low, high)?;
            lanes /= 2;
            result = self.fold_halves(block, opcode, result)?;
            lanes /= 2;
        } else if bits == 256 {
            // The upper half onto the lower one, which a 128-bit instruction reads as the XMM
            // register inside; the rest works on 128 bits.
            result = self.fold_halves(block, opcode, source)?;
            lanes /= 2;
        }
        let outer = self.ymm;
        self.ymm = false;
        let reduced = (|| -> Result<ValueId> {
            while lanes > 1 {
                lanes /= 2;
                let shifted = self.shift_bytes(block, result, lanes as u32 * width / 8, false)?;
                result = self.vector_binary(block, opcode, result, shifted)?;
            }
            self.register_move(
                block,
                if width == 64 {
                    MOVPQIto64rr
                } else {
                    MOVPDI2DIrr
                },
                result,
            )
        })();
        self.ymm = outer;
        reduced
    }

    /// A masked load or store that legalization kept, its mask integer lanes of the data's
    /// width: `vmaskmov*`, which leaves the memory of inactive lanes alone and does not fault on
    /// it, and loads zeros there. A load under a pass-through other than zero, poison or undef
    /// blends it in. The state after, and the loaded value.
    pub(super) fn select_masked_memory(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let arguments = matchers::call_arguments(self.cx, call);
        let store = name.starts_with("llvm.masked.store.");
        let (stored, pointer, mut rest, passthru, ty);
        if store {
            stored = Some(arguments[0]);
            pointer = arguments[1];
            rest = arguments[2..].to_vec();
            passthru = None;
            ty = matchers::value_type(self.cx, arguments[0]);
        } else {
            stored = None;
            pointer = arguments[0];
            rest = arguments[1..].to_vec();
            passthru = rest.pop();
            ty = matchers::value_type(self.cx, matchers::result_value(self.cx, call));
        }
        let mask = *rest.last().ok_or("a masked access without a mask")?;
        let block = self.parent(call);
        let outer = (self.ymm, self.zmm);
        self.ymm = self.is_ymm_operation(call);
        self.zmm = self.is_zmm_operation(call);
        let result = (|| -> Result<(Selected, Option<ValueId>)> {
            let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
            let wide = element_bits(element)? == 64;
            let floating = matches!(element, LlvmType::Float | LlvmType::Double);
            let address = self.match_address(pointer, 64, false, true)?;
            let width = element_bits(element)?;
            let (count, _) = vector_shape(&ty).ok_or("not a vector")?;
            let size = u64::from(width) * count;
            if size == 512 || matches!(width, 8 | 16) {
                return self.masked_memory_evex(
                    block,
                    call,
                    &address,
                    (stored, mask, passthru),
                    width,
                    size as u32,
                );
            }
            let integer = !floating && self.policy.features.contains(FeatureAVX2);
            let (load_form, store_form) = masked_move_forms(integer, wide);
            let opcode = self.form(if store { store_form } else { load_form })?;
            let state = self.state_input(call);
            let mut builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src1", self.vector_input(mask));
            if let Some(stored) = stored {
                builder = builder.reg("src2", self.vector_input(stored));
                builder = self.with_address(builder, "dst", &address, false)?;
            } else {
                builder = self.with_address(builder, "src2", &address, false)?;
            }
            let built = self.build(builder)?;
            let state = Selected::Value(built.state().expect("a masked move's state"));
            self.map_state(call, state);
            if store {
                return Ok((state, None));
            }
            let loaded = built.result("dst");
            let passthru = passthru.expect("a pass-through");
            if matchers::is_undef_or_poison(self.cx, passthru)
                || matchers::is_zeroinitializer(self.cx, passthru)
            {
                return Ok((state, Some(loaded)));
            }
            let blend = self.form(if element_bits(element)? == 64 {
                VBLENDVPDrrr
            } else {
                VBLENDVPSrrr
            })?;
            let selection = self.build(
                MachineBuilder::new(blend, block)
                    .reg("src1", self.vector_input(passthru))
                    .reg("src2", Input::Now(loaded))
                    .reg("src3", self.vector_input(mask)),
            )?;
            Ok((state, Some(selection.result("dst"))))
        })();
        (self.ymm, self.zmm) = outer;
        result
    }

    /// The constant lane index of an `extract_element` or `insert_element`, none when it is out
    /// of range.
    fn lane_index(&self, operation: OperationId) -> Result<Option<u64>> {
        let operands = self.cx.operation(operation).operands();
        let index = matchers::operand_value(self.cx, *operands.last().ok_or("no lane index")?);
        let constant = matchers::int_constant(self.cx, index)
            .ok_or("X86 vector lane indices must be constant")?;
        let bits = matchers::integer_bits(self.cx, index);
        let wrapped =
            num_integer::Integer::mod_floor(constant, &(num_bigint::BigInt::from(1) << bits));
        let vector = matchers::data_inputs(self.cx, operation)[0];
        let (count, _) =
            vector_shape(&matchers::value_type(self.cx, vector)).ok_or("not a vector")?;
        let number = num_traits::ToPrimitive::to_u64(&wrapped).ok_or("a lane index")?;
        Ok((number < count).then_some(number))
    }

    /// A 128-bit half of a 256-bit value.
    pub(super) fn extract_half(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        upper: bool,
    ) -> Result<ValueId> {
        let input = self.vector_input(value);
        let built = self.build(
            MachineBuilder::new(VEXTRACTI128rri, block)
                .reg("src1", input)
                .imm("src2", i128::from(upper)),
        )?;
        Ok(built.result("dst"))
    }

    /// Whether all constant lanes above lane zero are zero or unspecified.
    fn zero_other_lanes(&self, source: ValueId) -> bool {
        if matchers::is_zeroinitializer(self.cx, source) {
            return true;
        }
        if !matchers::matches(self.cx, source, &[GenericOp::Constant]) {
            return false;
        }
        matchers::int_lanes(self.cx, source).is_some_and(|lanes| {
            lanes[1..]
                .iter()
                .all(|l| !matches!(l, matchers::IntLane::Value(v) if *v != 0))
        })
    }

    /// A store of a lane other than the first of a 128-bit half, of a vector only the store reads
    /// it from, straight from the half (`vextracti128` first for the upper half of a YMM
    /// register): a qword as `movhps`, and with SSE4.1 a float as `extractps $k`, an integer as
    /// `pextrb`/`pextrw`/`pextrd`/`pextrq $k` to memory. No shift down before a `movss` or
    /// `movd`. None for other stores.
    pub(super) fn select_lane_store(
        &mut self,
        store: OperationId,
        value: ValueId,
        pointer: ValueId,
    ) -> Result<Option<Selected>> {
        if self.cx.value(value).uses().len() != 1
            || !matchers::matches(self.cx, value, &[GenericOp::ExtractElement])
        {
            return Ok(None);
        }
        let extract =
            matchers::defining_op(self.cx, value).ok_or("an extract without its operation")?;
        let source = matchers::data_inputs(self.cx, extract)[0];
        let ty = matchers::value_type(self.cx, source);
        let index = self.lane_index(extract)?;
        let Some((_, element)) = vector_shape(&ty) else {
            return Ok(None);
        };
        let bits = vector_bits(&ty).unwrap_or(0);
        let Some(index) = index else { return Ok(None) };
        if !matches!(bits, 128 | 256) {
            return Ok(None);
        }
        let Ok(width) = element_bits(element) else {
            return Ok(None);
        };
        let lanes = u64::from(128 / width);
        let lane = index % lanes;
        if lane == 0 {
            return Ok(None);
        }
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        let opcode = if width == 64 && lane == 1 {
            Some(MOVHPSmr)
        } else if self.policy.features.contains(FeatureSSE41) {
            match (width, floating) {
                (32, true) => Some(EXTRACTPSmri),
                (32, false) => Some(PEXTRDmri),
                (16, false) => Some(PEXTRWmri),
                (8, false) => Some(PEXTRBmri),
                _ => None,
            }
        } else {
            None
        };
        let Some(opcode) = opcode else {
            return Ok(None);
        };
        let block = self.parent(store);
        let half = if bits == 256 {
            self.extract_half(block, source, index >= lanes)?
        } else {
            source
        };
        let address = self.match_address(pointer, 64, false, true)?;
        let state = self.state_input(store);
        let input = self.vector_input(half);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        builder = if opcode == MOVHPSmr {
            builder.reg("src", input)
        } else {
            builder.reg("src1", input).imm("src2", i128::from(lane))
        };
        let builder = self.with_address(builder, "dst", &address, false)?;
        let built = self.build(builder)?;
        Ok(Some(Selected::Value(
            built.state().expect("a store's state"),
        )))
    }

    fn vector_extract(&mut self, instruction: OperationId) -> Result<Selected> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let ty = matchers::value_type(self.cx, source);
        let (count, _) = vector_shape(&ty).ok_or("not a vector")?;
        let index = self.lane_index(instruction)?;
        let block = self.parent(instruction);
        if vector_bits(&ty)? == 512 {
            // From the 128 bits that hold the lane (vextracti32x4).
            return self.extract_zmm(block, source, &ty, index);
        }
        if vector_bits(&ty)? == 256 {
            // From the 128-bit half that holds the lane (vextracti128).
            let lanes = count / 2;
            let upper = index.is_some_and(|i| i >= lanes);
            let half = self.extract_half(block, source, upper)?;
            let outer = self.ymm;
            self.ymm = false;
            let result = self.extract_lane(block, half, &ty, count / 2, index.map(|i| i % lanes));
            self.ymm = outer;
            return result;
        }
        self.extract_lane(block, source, &ty, count, index)
    }

    pub(super) fn extract_lane(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        ty: &LlvmType,
        _lanes: u64,
        index: Option<u64>,
    ) -> Result<Selected> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(
            element,
            LlvmType::Half | LlvmType::BFloat | LlvmType::Float | LlvmType::Double
        );
        if let Some(index) = index.filter(|&i| i > 0 && !floating) {
            // pextrw (SSE2) and pextrb/d/q (SSE4.1) take the lane directly.
            let sse41 = self.policy.features.contains(FeatureSSE41);
            let opcode = match (width, sse41) {
                (16, _) => Some(PEXTRWrri),
                (8, true) => Some(PEXTRBrri),
                (32, true) => Some(PEXTRDrri),
                (64, true) => Some(PEXTRQrri),
                _ => None,
            };
            if let Some(opcode) = opcode {
                let input = self.vector_input(source);
                let built = self.build(
                    MachineBuilder::new(opcode, block)
                        .reg("src1", input)
                        .imm("src2", i128::from(index)),
                )?;
                return Ok(Selected::Value(built.result("dst")));
            }
            if width == 8 {
                return Ok(Selected::Value(
                    self.extract_byte_of_word(block, source, index)?,
                ));
            }
        }
        if *element == LlvmType::Float
            && index == Some(1)
            && self
                .policy
                .features
                .contains(crate::x86::features::FeatureSSE3)
        {
            // Only the scalar low lane is demanded. MOVSHDUP copies lane 1 there without an
            // integer-domain shift or a tied destination.
            return Ok(Selected::Value(
                self.vector_unary(block, MOVSHDUPrr, "src", source, None)?,
            ));
        }
        let value = match index {
            None => self.bits128(0)?,
            Some(index) => self.shift_bytes(block, source, index as u32 * width / 8, false)?,
        };
        if floating {
            return Ok(self.selected_or_forward(value));
        }
        let opcode = if width == 64 {
            MOVPQIto64rr
        } else {
            MOVPDI2DIrr
        };
        let input = self.vector_input(value);
        Ok(Selected::Value(
            self.build(MachineBuilder::new(opcode, block).reg("src", input))?
                .result("dst"),
        ))
    }

    /// Byte `index` without SSE4.1's `pextrb`: `pextrw` of the word that holds it, shifted down by
    /// a byte for an odd one, as LLVM's LowerEXTRACT_VECTOR_ELT does; the bits above the byte are
    /// the reader's to ignore.
    fn extract_byte_of_word(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        index: u64,
    ) -> Result<ValueId> {
        let input = self.vector_input(source);
        let word = self
            .build(
                MachineBuilder::new(PEXTRWrri, block)
                    .reg("src1", input)
                    .imm("src2", i128::from(index / 2)),
            )?
            .result("dst");
        if index.is_multiple_of(2) {
            return Ok(word);
        }
        self.binary_immediate(block, SHR32ri, word, 8)
    }

    /// The whole register shifted by `count` bytes.
    pub(super) fn shift_bytes(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        count: u32,
        left: bool,
    ) -> Result<ValueId> {
        if count == 0 {
            return Ok(value);
        }
        self.vector_unary(
            block,
            if left { PSLLDQri } else { PSRLDQri },
            "src1",
            value,
            Some(i128::from(count)),
        )
    }

    pub(super) fn register_move(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        value: ValueId,
    ) -> Result<ValueId> {
        let input = self.vector_input(value);
        Ok(self
            .build(MachineBuilder::new(opcode, block).reg("src", input))?
            .result("dst"))
    }

    /// The value in an XMM register whose low 16 bits are the i16 `bits`: a `half` they are the bits
    /// of, or a vector they are lane 0 of.
    pub(super) fn low_word(&self, bits: ValueId) -> Result<Option<ValueId>> {
        if matchers::matches(self.cx, bits, &[GenericOp::Bitcast]) {
            let half = matchers::input_value(self.cx, bits, 0);
            let ty = matchers::value_type(self.cx, half);
            return Ok(matches!(ty, LlvmType::Half | LlvmType::BFloat).then_some(half));
        }
        if !matchers::matches(self.cx, bits, &[GenericOp::ExtractElement]) {
            return Ok(None);
        }
        let extract = matchers::defining_op(self.cx, bits).expect("an extract");
        let inputs = matchers::data_inputs(self.cx, extract);
        let ty = matchers::value_type(self.cx, inputs[0]);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        Ok((*element == LlvmType::Integer(16)
            && vector_bits(&ty)? <= 128
            && matchers::int_constant(self.cx, inputs[1])
                .is_some_and(|index| *index == num_bigint::BigInt::ZERO))
        .then_some(inputs[0]))
    }

    fn vector_insert(&mut self, instruction: OperationId) -> Result<Selected> {
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (source, scalar) = (inputs[0], inputs[1]);
        let result = matchers::result_value(self.cx, instruction);
        let ty = matchers::value_type(self.cx, result);
        let index = self.lane_index(instruction)?;
        let block = self.parent(instruction);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        if vector_bits(&ty)? == 512 {
            if index.is_none() {
                return Ok(Selected::Value(self.constant_bits(0, 0, 512)?));
            }
            if crate::x86::vector_policy::zero_lane_insert(self.cx, instruction)
                && matches!(element_bits(element)?, 32 | 64)
            {
                return Ok(Selected::Value(self.zero_lane_zmm(block, scalar, &ty)?));
            }
            return Ok(Selected::Value(self.insert_zmm(block, instruction, &ty)?));
        }
        if vector_bits(&ty)? == 256 {
            return match index {
                None => Ok(Selected::Value(self.constant_bits(0, 0, 256)?)),
                Some(_) => Ok(Selected::Value(self.insert_ymm(block, instruction, &ty)?)),
            };
        }
        let Some(index) = index else {
            return Ok(Selected::Value(self.bits128(0)?));
        };
        if index == 0
            && *element == LlvmType::Integer(16)
            && matchers::is_undef_or_poison(self.cx, source)
            && let Some(word) = self.low_word(scalar)?
        {
            return Ok(Selected::Forward(word));
        }
        if *element == LlvmType::Integer(8)
            && !self.policy.features.contains(FeatureSSE41)
            && let Some(paired) = self.insert_byte_pairs(block, instruction, &ty)?
        {
            return Ok(self.selected_or_forward(paired));
        }
        self.insert_lane(block, source, scalar, &ty, index)
            .map(|v| self.selected_or_forward(v))
    }

    /// Build adjacent byte lanes as words for SSE2's PINSRW. Only absorb inserts whose sole
    /// reader is the next insert in this block. Preserve untouched bytes, and take the last
    /// write to each lane.
    fn insert_byte_pairs(
        &mut self,
        block: crate::ir::BlockId,
        instruction: OperationId,
        ty: &LlvmType,
    ) -> Result<Option<ValueId>> {
        let mut scalars: std::collections::BTreeMap<u64, ValueId> =
            std::collections::BTreeMap::new();
        let mut operation = instruction;
        let mut source = matchers::result_value(self.cx, instruction);
        while let Some(index) = self.lane_index(operation)? {
            let parts = matchers::data_inputs(self.cx, operation);
            source = parts[0];
            scalars.entry(index).or_insert(parts[1]);
            let chained = matchers::matches(self.cx, source, &[GenericOp::InsertElement]) && {
                let insert = matchers::defining_op(self.cx, source).expect("an insert");
                let last = *self
                    .cx
                    .operation(insert)
                    .operands()
                    .last()
                    .expect("an index");
                matchers::int_constant(self.cx, matchers::operand_value(self.cx, last)).is_some()
                    && self.cx.value(source).uses().len() == 1
                    && self.parent(insert) == block
            };
            if !chained {
                break;
            }
            operation = matchers::defining_op(self.cx, source).expect("an insert");
        }
        let pairs: Vec<u64> = scalars
            .keys()
            .copied()
            .filter(|i| i % 2 == 0 && scalars.contains_key(&(i + 1)))
            .collect();
        if pairs.is_empty() {
            return Ok(None);
        }
        let (count, _) = vector_shape(ty).ok_or("not a vector")?;
        let word_type = LlvmType::Vector {
            count: count / 2,
            scalable: false,
            element: Box::new(LlvmType::Integer(16)),
        };
        let mut result = source;
        for index in pairs {
            // The low byte must be clean: narrow arithmetic may leave arbitrary upper bits. The
            // high byte need not be extended, since PINSRW reads only the low word after the
            // shift.
            let low_scalar = scalars.remove(&index).expect("a low byte");
            let low = self.extended(block, low_scalar, 8, 32, false)?;
            let high = scalars.remove(&(index + 1)).expect("a high byte");
            let high_input = self.vector_input(high);
            let shifted = self.build(
                MachineBuilder::new(SHL32ri, block)
                    .reg("src1", high_input)
                    .imm("src2", 8),
            )?;
            let merged = self.build(
                MachineBuilder::new(OR32rr, block)
                    .reg("src1", Input::Now(low))
                    .reg("src2", Input::Now(shifted.result("dst"))),
            )?;
            result =
                self.insert_lane(block, result, merged.result("dst"), &word_type, index / 2)?;
        }
        for (index, scalar) in scalars {
            result = self.insert_lane(block, result, scalar, ty, index)?;
        }
        Ok(Some(result))
    }

    /// A chain of inserts into a 256-bit vector, inserts that only the next one reads: each
    /// 128-bit half with lanes to set is built in an XMM register as for 128 bits, from the half
    /// of the chain's first vector (`vextracti128`) or from nothing, and put into that vector or
    /// a zeroed register (`vinserti128`).
    fn insert_ymm(
        &mut self,
        block: crate::ir::BlockId,
        instruction: OperationId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (count, element) = vector_shape(ty).ok_or("not a vector")?;
        let lanes = count / 2;
        let mut scalars: Vec<(u64, ValueId)> = Vec::new();
        let mut current = matchers::result_value(self.cx, instruction);
        let source;
        loop {
            let operation = matchers::defining_op(self.cx, current).expect("an insert");
            let last = *self
                .cx
                .operation(operation)
                .operands()
                .last()
                .expect("an index");
            let index = matchers::int_constant(self.cx, matchers::operand_value(self.cx, last))
                .and_then(num_traits::ToPrimitive::to_u64)
                .ok_or("a constant lane index")?;
            let parts = matchers::data_inputs(self.cx, operation);
            let (next, scalar) = (parts[0], parts[1]);
            // The last insert of a lane wins.
            if !scalars.iter().any(|(i, _)| *i == index) {
                scalars.push((index, scalar));
            }
            let chained = matchers::matches(self.cx, next, &[GenericOp::InsertElement]) && {
                let insert = matchers::defining_op(self.cx, next).expect("an insert");
                let last = *self
                    .cx
                    .operation(insert)
                    .operands()
                    .last()
                    .expect("an index");
                matchers::int_constant(self.cx, matchers::operand_value(self.cx, last)).is_some()
                    && self.cx.value(next).uses().len() == 1
                    && self.parent(insert) == block
            };
            if !chained {
                source = next;
                break;
            }
            current = next;
        }
        let undefined = matchers::is_undef_or_poison(self.cx, source);
        let widened = if undefined {
            None
        } else {
            self.widened(source)
        };
        if let Some(widened) = widened
            && scalars.iter().any(|(i, _)| *i >= lanes)
        {
            return self.insert_widened(block, widened, &scalars, ty);
        }
        let mut result: Option<ValueId> = if undefined {
            Some(self.constant_bits(0, 0, 256)?)
        } else {
            None
        };
        let half_type = LlvmType::Vector {
            count: lanes,
            scalable: false,
            element: Box::new(element.clone()),
        };
        for upper in [false, true] {
            let indices: Vec<u64> = scalars
                .iter()
                .map(|(i, _)| *i)
                .filter(|&i| (i >= lanes) == upper)
                .collect();
            if indices.is_empty() {
                continue;
            }
            if indices == [0] && result.is_none() && self.blends_lane_zero(ty, source) {
                let scalar = scalars.iter().find(|(i, _)| *i == 0).expect("lane 0").1;
                result = Some(self.blend_lane_zero(block, source, scalar, ty)?);
                continue;
            }
            let outer = self.ymm;
            self.ymm = false;
            let built = (|| -> Result<ValueId> {
                let mut half = if undefined {
                    source
                } else {
                    self.extract_half(block, source, upper)?
                };
                let mut sorted = indices.clone();
                sorted.sort_unstable();
                for i in sorted {
                    let scalar = scalars.iter().find(|(k, _)| *k == i).expect("a scalar").1;
                    half = self.insert_lane(block, half, scalar, &half_type, i % lanes)?;
                }
                Ok(half)
            })();
            self.ymm = outer;
            let half = built?;
            let first = match result {
                None => self.vector_input(source),
                Some(r) => Input::Now(r),
            };
            let second = self.vector_input(half);
            let put = self.build(
                MachineBuilder::new(VINSERTI128rri, block)
                    .reg("src1", first)
                    .reg("src2", second)
                    .imm("src3", i128::from(upper)),
            )?;
            result = Some(put.result("dst"));
        }
        result.ok_or_else(|| "an insert chain without lanes".to_string())
    }

    /// For a shuffle that widens a 128-bit vector to 256 bits, its lanes in place and the upper
    /// half undefined, that vector and the undefined one the upper half reads: what a split of a
    /// wider vector makes of a 128-bit piece (Python `_widened`).
    pub(super) fn widened(&self, value: ValueId) -> Option<(ValueId, ValueId)> {
        if !matchers::matches(self.cx, value, &[GenericOp::ShuffleVector]) {
            return None;
        }
        let shuffle = matchers::defining_op(self.cx, value)?;
        let operands = self.cx.operation(shuffle).operands();
        let source = matchers::operand_value(self.cx, operands[0]);
        let other = matchers::operand_value(self.cx, operands[1]);
        let ty = matchers::value_type(self.cx, source);
        let (lanes, _) = vector_shape(&ty)?;
        if vector_bits(&ty).ok()? != 128
            || vector_bits(&matchers::value_type(self.cx, value)).ok()? != 256
        {
            return None;
        }
        let undefined = self.undefined_vector(other, 4)?;
        let mask = matchers::vector_mask(self.cx, value)?;
        let lanes = lanes as usize;
        if mask
            .iter()
            .enumerate()
            .any(|(i, lane)| lane.is_some_and(|l| l != i && l < lanes))
        {
            return None;
        }
        if mask[lanes..]
            .iter()
            .any(|lane| lane.is_some_and(|l| l < lanes))
        {
            return None;
        }
        Some((source, undefined))
    }

    /// An undef or poison vector that `value` is, or a shuffle of only such vectors is, as
    /// splitting leaves of an undefined piece; none where some lane may be defined (Python
    /// `_undefined`).
    pub(super) fn undefined_vector(&self, value: ValueId, depth: u32) -> Option<ValueId> {
        if matchers::is_undef_or_poison(self.cx, value) {
            return Some(value);
        }
        if depth == 0 || !matchers::matches(self.cx, value, &[GenericOp::ShuffleVector]) {
            return None;
        }
        let mask = matchers::vector_mask(self.cx, value)?;
        let shuffle = matchers::defining_op(self.cx, value)?;
        let operands: Vec<ValueId> = self
            .cx
            .operation(shuffle)
            .operands()
            .iter()
            .map(|&o| matchers::operand_value(self.cx, o))
            .collect();
        let (lanes, _) = vector_shape(&matchers::value_type(self.cx, operands[0]))?;
        let mut leaf = None;
        for lane in mask.into_iter().flatten() {
            leaf = Some(self.undefined_vector(operands[lane / lanes as usize], depth - 1)?);
        }
        match leaf {
            Some(leaf) => Some(leaf),
            None => self.undefined_vector(operands[0], depth - 1),
        }
    }

    /// Inserts into a widened 128-bit vector with lanes to set in the upper half: the upper half
    /// built from nothing, `vmovq` for its lane 0, and put above the lower one, read as the YMM
    /// register around it (`vinserti128 $1`). Neither the widening nor its undefined upper half
    /// needs an instruction (Python `_insert_widened`).
    fn insert_widened(
        &mut self,
        block: crate::ir::BlockId,
        widened: (ValueId, ValueId),
        scalars: &[(u64, ValueId)],
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (count, element) = vector_shape(ty).ok_or("not a vector")?;
        let lanes = count / 2;
        let half_type = LlvmType::Vector {
            count: lanes,
            scalable: false,
            element: Box::new(element.clone()),
        };
        let mut halves = [widened.0, widened.1];
        let mut sorted: Vec<(u64, ValueId)> = scalars.to_vec();
        sorted.sort_unstable_by_key(|(i, _)| *i);
        let outer = self.ymm;
        self.ymm = false;
        let built = (|| -> Result<()> {
            for (i, scalar) in sorted {
                let upper = usize::from(i >= lanes);
                halves[upper] =
                    self.insert_lane(block, halves[upper], scalar, &half_type, i % lanes)?;
            }
            Ok(())
        })();
        self.ymm = outer;
        built?;
        let (low, high) = (self.vector_input(halves[0]), self.vector_input(halves[1]));
        let put = self.build(
            MachineBuilder::new(VINSERTI128rri, block)
                .reg("src1", low)
                .reg("src2", high)
                .imm("src3", 1),
        )?;
        let operation = put.op;
        // The first operand reads the 128-bit vector as the YMM register around it.
        self.read_around_operand(operation, 0);
        Ok(put.result("dst"))
    }

    /// Whether `blend_lane_zero` inserts lane 0 of `ty` into `source`.
    fn blends_lane_zero(&self, ty: &LlvmType, source: ValueId) -> bool {
        let Some((_, element)) = vector_shape(ty) else {
            return false;
        };
        matches!(element, LlvmType::Float | LlvmType::Double)
            || (matches!(element, LlvmType::Integer(_) | LlvmType::Pointer { .. })
                && element_bits(element).is_ok_and(|w| matches!(w, 32 | 64))
                && !matchers::matches(self.cx, source, &[GenericOp::Constant]))
    }

    /// Lane 0 of the scalar's register, read as the YMM register around it, over `source`
    /// (`vblendpd $1`). An integer goes into an XMM register first (`vmovd`/`vmovq`, from memory
    /// where it is a load only this reads), and `vpblendd` takes its dwords.
    fn blend_lane_zero(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        scalar: ValueId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let (opcode, immediate, moved);
        match element {
            LlvmType::Double => {
                opcode = VBLENDPDYrri;
                immediate = 1;
                moved = None;
            }
            LlvmType::Float => {
                opcode = VBLENDPSYrri;
                immediate = 1;
                moved = None;
            }
            _ => {
                let width = element_bits(element)?;
                opcode = VPBLENDDYrri;
                immediate = if width == 32 { 1 } else { 3 };
                let outer = self.ymm;
                self.ymm = false;
                let made = (|| -> Result<ValueId> {
                    if let Some(loaded) =
                        self.insert_memory_lane(block, source, scalar, ty, 0, true)?
                    {
                        return Ok(loaded);
                    }
                    self.register_move(
                        block,
                        if width == 64 {
                            MOV64toPQIrr
                        } else {
                            MOVDI2PDIrr
                        },
                        scalar,
                    )
                })();
                self.ymm = outer;
                moved = Some(made?);
            }
        }
        let first = self.vector_input(source);
        let second = match moved {
            Some(value) => Input::Now(value),
            None => self.vector_input(scalar),
        };
        let blend = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", first)
                .reg("src2", second)
                .imm("src3", immediate),
        )?;
        self.read_around(blend.op);
        Ok(blend.result("dst"))
    }

    pub(super) fn insert_lane(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        scalar: ValueId,
        ty: &LlvmType,
        index: u64,
    ) -> Result<ValueId> {
        if let Some(folded) = self.insert_memory_lane(block, source, scalar, ty, index, false)? {
            return Ok(folded);
        }
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let integer = matches!(element, LlvmType::Integer(_) | LlvmType::Pointer { .. });
        let sse41 = self.policy.features.contains(FeatureSSE41);
        let undefined = matchers::is_undef_or_poison(self.cx, source);
        if index == 0
            && integer
            && (width >= 32 || !(width == 16 || sse41))
            && self.zero_other_lanes(source)
        {
            // MOVD/MOVQ clear the remaining lanes without retaining a zero vector. A narrow byte
            // needs clearing first where PINSRB is unavailable.
            let value = if width < 32 {
                self.extended(block, scalar, width, 32, false)?
            } else {
                scalar
            };
            let opcode = if width == 64 {
                MOV64toPQIrr
            } else {
                MOVDI2PDIrr
            };
            return self.register_move(block, opcode, value);
        }
        if !undefined && integer && (width == 16 || sse41) {
            // pinsrw (SSE2) and pinsrb/d/q (SSE4.1) put a register in a lane.
            let opcode = match width {
                8 => PINSRBrri,
                16 => PINSRWrri,
                32 => PINSRDrri,
                _ => PINSRQrri,
            };
            let (a, b) = (self.vector_input(source), self.vector_input(scalar));
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", a)
                    .reg("src2", b)
                    .imm("src3", i128::from(index)),
            )?;
            return Ok(built.result("dst"));
        }
        if !undefined && *element == LlvmType::Float && sse41 {
            // insertps: lane 0 of the scalar's register into lane `index`.
            let (a, b) = (self.vector_input(source), self.vector_input(scalar));
            let built = self.build(
                MachineBuilder::new(INSERTPSrri, block)
                    .reg("src1", a)
                    .reg("src2", b)
                    .imm("src3", i128::from(index << 4)),
            )?;
            return Ok(built.result("dst"));
        }
        let mut value = scalar;
        if integer {
            let opcode = if width == 64 {
                MOV64toPQIrr
            } else {
                MOVDI2PDIrr
            };
            value = self.register_move(block, opcode, scalar)?;
        }
        if undefined {
            // Every other lane is undefined, so the scalar's register serves as it is, moved up
            // to its lane: no zeros or mask to blend in.
            if index == 0 {
                return Ok(value);
            }
            if width == 64 {
                return self.vector_binary_imm(block, SHUFPDrri, value, value, 0);
            }
            return self.shift_bytes(block, value, index as u32 * width / 8, true);
        }
        if width == 64 {
            // Each source contributes one qword; the other scalar bits do not matter.
            let (first, second) = if index == 0 {
                (value, source)
            } else {
                (source, value)
            };
            return self.vector_binary_imm(
                block,
                SHUFPDrri,
                first,
                second,
                if index == 0 { 2 } else { 0 },
            );
        }
        let mask = (1u128 << width) - 1;
        let mask_value = self.bits128(mask)?;
        let low = self.vector_binary(block, ANDPSrr, value, mask_value)?;
        let inserted = self.shift_bytes(block, low, index as u32 * width / 8, true)?;
        let keep = self.bits128(u128::MAX ^ (mask << (index as u32 * width)))?;
        let kept = self.vector_binary(block, ANDPSrr, source, keep)?;
        self.vector_binary(block, ORPSrr, kept, inserted)
    }

    /// Read exactly one scalar lane into an XMM vector without a GPR copy; with `undefined`, into
    /// one whose other lanes nothing reads.
    fn insert_memory_lane(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        scalar: ValueId,
        ty: &LlvmType,
        index: u64,
        undefined: bool,
    ) -> Result<Option<ValueId>> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let integer = matches!(element, LlvmType::Integer(_) | LlvmType::Pointer { .. });
        let undefined = undefined
            || matchers::is_undef_or_poison(self.cx, source)
            || (index == 0 && integer && matches!(width, 32 | 64) && self.zero_other_lanes(source));
        let sse41 = self.policy.features.contains(FeatureSSE41);
        let mut immediate = None;
        let opcode = if !undefined && width == 64 {
            if index > 0 { MOVHPDrm } else { MOVLPDrm }
        } else if !undefined && integer && (width == 16 || sse41) {
            immediate = Some(index as i128);
            match width {
                8 => PINSRBrmi,
                16 => PINSRWrmi,
                32 => PINSRDrmi,
                _ => PINSRQrmi,
            }
        } else if !undefined && *element == LlvmType::Float && sse41 {
            immediate = Some((index << 4) as i128);
            INSERTPSrmi
        } else if undefined && integer && matches!(width, 32 | 64) {
            if width == 32 {
                MOVDI2PDIrm
            } else {
                MOV64toPQIrm
            }
        } else {
            return Ok(None);
        };
        let Some((load, address)) = self.match_load_address_operand(scalar, &Fold::default())?
        else {
            return Ok(None);
        };
        let state = self.state_input(load);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        if !undefined {
            builder = builder.reg("src1", self.vector_input(source));
        }
        if let Some(immediate) = immediate {
            builder = builder.imm("src3", immediate);
        }
        let builder = self.with_address(
            builder,
            if undefined { "src" } else { "src2" },
            &address,
            false,
        )?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        let result = built.result("dst");
        if !undefined || index == 0 {
            return Ok(Some(result));
        }
        if width == 64 {
            return Ok(Some(
                self.vector_binary_imm(block, SHUFPDrri, result, result, 0)?,
            ));
        }
        Ok(Some(self.shift_bytes(
            block,
            result,
            index as u32 * width / 8,
            true,
        )?))
    }

    /// A shift of byte lanes, which SSE2 lacks, as LLVM does it: a shift of words with the bits
    /// that crossed into a byte masked off; an arithmetic one shifts logically and moves the sign
    /// down with `(x ^ m) - m`, m the shifted sign bit.
    pub(super) fn byte_shift(
        &mut self,
        block: crate::ir::BlockId,
        op: GenericOp,
        source: ValueId,
        count: u32,
    ) -> Result<ValueId> {
        if count >= 8 {
            return self.bits128(0);
        }
        if count == 0 {
            return if self.is_selected(source) {
                Ok(source)
            } else {
                self.vector_unary(block, PSRLWri, "src1", source, Some(0))
            };
        }
        let splat = |this: &mut Self, byte: u32| this.splat(i128::from(byte), 8);
        if op == GenericOp::Shl {
            let shifted =
                self.vector_unary(block, PSLLWri, "src1", source, Some(i128::from(count)))?;
            let mask = splat(self, (0xFF << count) & 0xFF)?;
            return self.vector_binary(block, ANDPSrr, shifted, mask);
        }
        let shifted = self.vector_unary(block, PSRLWri, "src1", source, Some(i128::from(count)))?;
        let mask = splat(self, 0xFF >> count)?;
        let logical = self.vector_binary(block, ANDPSrr, shifted, mask)?;
        if op == GenericOp::Lshr {
            return Ok(logical);
        }
        let sign = splat(self, 0x80 >> count)?;
        let flipped = self.vector_binary(block, XORPSrr, logical, sign)?;
        self.vector_binary(block, PSUBBrr, flipped, sign)
    }

    /// The low products of dword lanes.
    pub(super) fn multiply_dwords(
        &mut self,
        block: crate::ir::BlockId,
        a: ValueId,
        b: ValueId,
    ) -> Result<ValueId> {
        if self.policy.features.contains(FeatureSSE41) {
            return self.vector_binary(block, PMULLDrr, a, b);
        }
        let even = self.vector_binary(block, PMULUDQrr, a, b)?;
        let a_odd = self.vector_unary(block, PSRLDQri, "src1", a, Some(4))?;
        let b_odd = self.vector_unary(block, PSRLDQri, "src1", b, Some(4))?;
        let odd = self.vector_binary(block, PMULUDQrr, a_odd, b_odd)?;
        // Keep the low half of each product, then interleave even and odd lanes.
        let even = self.vector_unary(block, PSHUFDri, "src1", even, Some(0x88))?;
        let odd = self.vector_unary(block, PSHUFDri, "src1", odd, Some(0x88))?;
        self.vector_binary(block, PUNPCKLDQrr, even, odd)
    }

    /// The (add, subtract, logical and arithmetic right shift, left shift) of `lane`-bit lanes.
    fn lane_ops(lane: u32) -> (Opcode, Opcode, Opcode, Opcode, Opcode) {
        match lane {
            16 => (PADDWrr, PSUBWrr, PSRLWri, PSRAWri, PSLLWri),
            64 => (PADDQrr, PSUBQrr, PSRLQri, VPSRAQZ128ri, PSLLQri),
            _ => (PADDDrr, PSUBDrr, PSRLDri, PSRADri, PSLLDri),
        }
    }

    fn shift_lanes(
        &mut self,
        block: crate::ir::BlockId,
        op: Opcode,
        value: ValueId,
        count: u32,
    ) -> Result<ValueId> {
        if count == 0 {
            Ok(value)
        } else {
            self.vector_unary(block, op, "src1", value, Some(i128::from(count)))
        }
    }

    /// The high halves of `x * magic` in dword lanes: `pmuludq` (`pmuldq`) of the even lanes and
    /// of the odd ones moved down, the high dwords of the products put back together. Without
    /// SSE4.1 a signed high half is the unsigned one corrected for negative factors. ZMM registers
    /// have no `pblendw`: one `vpermt2d` takes the high dwords of both products, as llc's.
    fn multiply_high_dwords(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        magic: i128,
        signed: bool,
    ) -> Result<ValueId> {
        let sse41 = self.policy.features.contains(FeatureSSE41);
        let factor = self.splat(magic, 32)?;
        let opcode = if signed && sse41 { PMULDQrr } else { PMULUDQrr };
        let even = self.vector_binary(block, opcode, x, factor)?;
        let shuffled = self.vector_unary(block, PSHUFDri, "src1", x, Some(0xF5))?;
        let odd = self.vector_binary(block, opcode, shuffled, factor)?;
        let high = if self.zmm {
            // Lane 2i from the even products' dword 2i + 1, lane 2i + 1 from the odd ones'
            // (indices from 16 name the second table).
            let mut words = [0u128; 4];
            for k in 0..16u32 {
                let index = u128::from(k | 1 | if k & 1 != 0 { 16 } else { 0 });
                words[(k / 4) as usize] |= index << (32 * (k % 4));
            }
            let indices = self.constant_words(&words, 512)?;
            self.build(
                MachineBuilder::new(VPERMT2DZrr, block)
                    .reg("src1", Input::Now(even))
                    .reg("src2", Input::Now(indices))
                    .reg("src3", Input::Now(odd)),
            )?
            .result("dst")
        } else if sse41 {
            let even = self.vector_unary(block, PSRLQri, "src1", even, Some(32))?;
            self.vector_binary_imm(block, PBLENDWrri, even, odd, 0xCC)?
        } else {
            let even = self.vector_unary(block, PSHUFDri, "src1", even, Some(0xDD))?;
            let odd = self.vector_unary(block, PSHUFDri, "src1", odd, Some(0xDD))?;
            self.vector_binary(block, PUNPCKLDQrr, even, odd)?
        };
        if signed && !sse41 {
            let negative = self.vector_unary(block, PSRADri, "src1", x, Some(31))?;
            let correction = self.vector_binary(block, ANDPSrr, negative, factor)?;
            let mut high = self.vector_binary(block, PSUBDrr, high, correction)?;
            if magic < 0 {
                high = self.vector_binary(block, PSUBDrr, high, x)?;
            }
            return Ok(high);
        }
        Ok(high)
    }

    /// The high half of each unsigned qword product, from four dword products (Python
    /// `_multiply_high_qwords`).
    ///
    /// PMULUDQ multiplies the low dwords of each qword. After adding the low product's carry to
    /// the first cross product, split that result before adding the other cross product so no
    /// partial sum loses a carry.
    fn multiply_high_qwords(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        magic: i128,
    ) -> Result<ValueId> {
        let low_mask = (1i128 << 32) - 1;
        let lo = self.splat(magic & low_mask, 64)?;
        let hi = self.splat(magic >> 32, 64)?;
        let xhi = self.vector_unary(block, PSRLQri, "src1", x, Some(32))?;
        let low = self.vector_binary(block, PMULUDQrr, x, lo)?;
        let high = self.vector_binary(block, PMULUDQrr, xhi, hi)?;
        let cross_left = self.vector_binary(block, PMULUDQrr, xhi, lo)?;
        let cross_right = self.vector_binary(block, PMULUDQrr, x, hi)?;
        let carry = self.vector_unary(block, PSRLQri, "src1", low, Some(32))?;
        let cross_left = self.vector_binary(block, PADDQrr, cross_left, carry)?;
        let left_high = self.vector_unary(block, PSRLQri, "src1", cross_left, Some(32))?;
        let mask = self.splat(low_mask, 64)?;
        let left_low = self.vector_binary(block, PANDrr, cross_left, mask)?;
        let middle = self.vector_binary(block, PADDQrr, cross_right, left_low)?;
        let right_high = self.vector_unary(block, PSRLQri, "src1", middle, Some(32))?;
        let carries = self.vector_binary(block, PADDQrr, left_high, right_high)?;
        self.vector_binary(block, PADDQrr, high, carries)
    }

    /// The high `width` bits of `x * magic` in each lane. Bytes are widened to words, whose low
    /// product holds the whole one.
    fn multiply_high(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        magic: i128,
        width: u32,
        signed: bool,
    ) -> Result<ValueId> {
        if width == 64 {
            if signed || !self.zmm {
                return Err("a qword multiply-high other than unsigned ZMM".into());
            }
            return self.multiply_high_qwords(block, x, magic);
        }
        if width == 32 {
            return self.multiply_high_dwords(block, x, magic, signed);
        }
        let factor = self.splat(magic, 16)?;
        if width == 16 {
            return self.vector_binary(block, if signed { PMULHWrr } else { PMULHUWrr }, x, factor);
        }
        let product = self.vector_binary(block, PMULLWrr, x, factor)?;
        self.vector_unary(
            block,
            if signed { PSRAWri } else { PSRLWri },
            "src1",
            product,
            Some(8),
        )
    }

    /// `x * factor` in `lane`-bit lanes, `factor > 1`. Dwords multiply by `2^a +- 2^b` with two
    /// shifts and an add or subtract, as LLVM does; words by `pmullw`.
    fn multiply_low(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        factor: i128,
        lane: u32,
    ) -> Result<ValueId> {
        let (add, sub, _, _, shl) = Self::lane_ops(lane);
        if lane == 32 {
            let low = factor & -factor;
            let b = low.trailing_zeros();
            for (high, plus) in [(factor - low, true), (factor + low, false)] {
                if high > 0 && high & (high - 1) == 0 {
                    let a = high.trailing_zeros();
                    let high = self.shift_lanes(block, shl, x, a)?;
                    let low = if b > 0 {
                        self.shift_lanes(block, shl, x, b)?
                    } else {
                        x
                    };
                    return self.vector_binary(block, if plus { add } else { sub }, high, low);
                }
            }
        }
        let value = self.splat(factor, lane)?;
        if lane == 64 {
            return self.vector_binary(block, VPMULLQZ128rr, x, value);
        }
        if lane == 16 {
            return self.vector_binary(block, PMULLWrr, x, value);
        }
        self.multiply_dwords(block, x, value)
    }

    /// `x / d` or `x % d` of `width`-bit lanes held in `lane`-bit register lanes, extended to them
    /// as `signed` says, with LLVM's sequences (`BuildUDIV`/`BuildSDIV`) and the constants of
    /// `isel/magic_division`. `d` is the divisor as a signed or unsigned number.
    #[allow(clippy::too_many_arguments)]
    fn divide_lanes(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        d: i128,
        width: u32,
        lane: u32,
        signed: bool,
        remainder: bool,
    ) -> Result<ValueId> {
        use crate::isel::magic_division as magic;
        use num_bigint::BigInt;
        use num_traits::ToPrimitive;
        let (add, sub, srl, sra, _) = Self::lane_ops(lane);
        let magnitude = d.abs();
        if magnitude & (magnitude - 1) == 0 {
            let k = magnitude.trailing_zeros();
            if !signed {
                if remainder {
                    let mask = self.splat(d - 1, lane)?;
                    return self.vector_binary(block, ANDPSrr, x, mask);
                }
                return self.shift_lanes(block, srl, x, k);
            }
            // Round towards zero: add 2^k - 1 to a negative dividend first.
            let sign = self.shift_lanes(block, sra, x, lane - 1)?;
            let bias = self.shift_lanes(block, srl, sign, lane - k)?;
            let biased = self.vector_binary(block, add, x, bias)?;
            if remainder {
                let mask = self.splat(-magnitude, lane)?;
                let rounded = self.vector_binary(block, ANDPSrr, biased, mask)?;
                return self.vector_binary(block, sub, x, rounded);
            }
            let q = self.shift_lanes(block, sra, biased, k)?;
            return if d < 0 {
                let zero = self.bits128(0)?;
                self.vector_binary(block, sub, zero, q)
            } else {
                Ok(q)
            };
        }
        let mut q;
        if signed {
            let plan = magic::signed_division(&BigInt::from(d), width);
            let m = plan.magic.to_i128().ok_or("a magic number")?;
            q = self.multiply_high(block, x, m, width, true)?;
            if d > 0 && m < 0 {
                q = self.vector_binary(block, add, q, x)?;
            } else if d < 0 && m > 0 {
                q = self.vector_binary(block, sub, q, x)?;
            }
            q = self.shift_lanes(block, sra, q, plan.shift)?;
            let sign = self.shift_lanes(block, srl, q, lane - 1)?;
            q = self.vector_binary(block, add, q, sign)?;
        } else {
            let plan = magic::unsigned_division(&BigInt::from(d), width, None);
            let m = plan.magic.to_i128().ok_or("a magic number")?;
            let mut dividend = self.shift_lanes(block, srl, x, plan.pre_shift)?;
            if plan.increment {
                // x + 1, saturating at the largest dividend (which the magic number divides as
                // well); bytes have room in their words.
                let ones = self.splat(1, lane)?;
                if width == 8 {
                    dividend = self.vector_binary(block, add, dividend, ones)?;
                } else if width == 16 {
                    dividend = self.vector_binary(block, PADDUSWrr, dividend, ones)?;
                } else if self.zmm {
                    // min(x, MAX - 1) + 1 saturates without expanding the mask.
                    let minimum = if width == 64 { VPMINUQZ128rr } else { PMINUDrr };
                    let bound = self.splat(-2, lane)?;
                    let clamped = self.vector_binary(block, minimum, dividend, bound)?;
                    dividend = self.vector_binary(block, add, clamped, ones)?;
                } else {
                    let all = self.bits128(u128::MAX)?;
                    let largest = self.vector_binary(block, PCMPEQDrr, dividend, all)?;
                    let stepped = self.vector_binary(block, sub, dividend, all)?;
                    dividend = self.vector_binary(block, add, stepped, largest)?;
                }
            }
            if width == 8 {
                let factor = self.splat(m, 16)?;
                let product = self.vector_binary(block, PMULLWrr, dividend, factor)?;
                q = self.shift_lanes(block, srl, product, 8 + plan.shift)?;
            } else {
                q = self.multiply_high(block, dividend, m, width, false)?;
                q = self.shift_lanes(block, srl, q, plan.shift)?;
            }
        }
        if !remainder {
            return Ok(q);
        }
        // x - q * d; a negative divisor adds q * |d|.
        let product = self.multiply_low(block, q, magnitude, lane)?;
        self.vector_binary(block, if d < 0 { add } else { sub }, x, product)
    }

    /// Byte lanes divided by `+-2^k` in place, by byte shifts: no multiply that needs words.
    fn divide_bytes_by_power_of_two(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        d: i128,
        signed: bool,
        remainder: bool,
    ) -> Result<ValueId> {
        let magnitude = d.abs();
        let k = magnitude.trailing_zeros();
        if !signed {
            if remainder {
                let mask = self.splat(d - 1, 8)?;
                return self.vector_binary(block, ANDPSrr, x, mask);
            }
            return self.byte_shift(block, GenericOp::Lshr, x, k);
        }
        // Round towards zero: add 2^k - 1 to a negative dividend first.
        let zero = self.bits128(0)?;
        let sign = self.vector_binary(block, PCMPGTBrr, zero, x)?;
        let bias = self.byte_shift(block, GenericOp::Lshr, sign, 8 - k)?;
        let biased = self.vector_binary(block, PADDBrr, x, bias)?;
        if remainder {
            let mask = self.splat(-magnitude, 8)?;
            let rounded = self.vector_binary(block, ANDPSrr, biased, mask)?;
            return self.vector_binary(block, PSUBBrr, x, rounded);
        }
        let q = self.byte_shift(block, GenericOp::Ashr, biased, k)?;
        if d < 0 {
            let zero = self.bits128(0)?;
            self.vector_binary(block, PSUBBrr, zero, q)
        } else {
            Ok(q)
        }
    }

    /// Divide by one nonzero constant in every lane using multiply-high sequences. Bytes widen
    /// to words; unsigned full-width qwords use dword partial products. The caller forwards the
    /// state chain.
    pub(super) fn select_constant_divrem(&mut self, instruction: OperationId) -> Result<ValueId> {
        let result = matchers::result_value(self.cx, instruction);
        let ty = matchers::value_type(self.cx, result);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (source, divisors) = (inputs[0], inputs[1]);
        let op = GenericOp::from_id(self.cx.opcode(instruction));
        let signed = matches!(op, Some(GenericOp::Sdiv | GenericOp::Srem));
        let remainder = matches!(op, Some(GenericOp::Srem | GenericOp::Urem));
        let lanes = if matchers::matches(self.cx, divisors, &[GenericOp::Constant]) {
            matchers::int_lanes(self.cx, divisors)
        } else {
            None
        };
        let mut values: Vec<u128> = Vec::new();
        for lane in lanes.iter().flatten() {
            let matchers::IntLane::Value(v) = lane else {
                values.clear();
                values.push(0);
                break;
            };
            if !values.contains(v) {
                values.push(*v);
            }
        }
        let qword = width == 64
            && self.zmm
            && !signed
            && (!remainder
                || self
                    .policy
                    .features
                    .contains(crate::x86::features::FeatureDQI));
        if (!matches!(width, 8 | 16 | 32) && !qword) || values.len() != 1 || values[0] == 0 {
            return Err("Unsupported x86 packed constant division".into());
        }
        let mut d = values[0] as i128;
        if signed && d >= 1 << (width - 1) {
            d -= 1 << width;
        }
        let block = self.parent(instruction);
        if d == 1 || d == -1 {
            // In the lanes themselves: -x wraps for the smallest dividend, as llc's does.
            if remainder {
                return self.bits128(0);
            }
            if d == 1 {
                return self
                    .select_value_now(source)?
                    .ok_or_else(|| "cannot select the dividend".to_string());
            }
            let opcode = match width {
                8 => PSUBBrr,
                16 => PSUBWrr,
                _ => PSUBDrr,
            };
            let zero = self.bits128(0)?;
            return self.vector_binary(block, opcode, zero, source);
        }
        if width == 8 && d.abs() & (d.abs() - 1) == 0 {
            return self.divide_bytes_by_power_of_two(block, source, d, signed, remainder);
        }
        if width > 8 {
            return self.divide_lanes(block, source, d, width, width, signed, remainder);
        }
        let mut halves = Vec::new();
        let mut unpacks = vec![PUNPCKLBWrr];
        if vector_bits(&ty)? >= 128 {
            unpacks.push(PUNPCKHBWrr);
        }
        for unpack in unpacks {
            let words = if signed {
                let words = self.vector_binary(block, unpack, source, source)?;
                self.vector_unary(block, PSRAWri, "src1", words, Some(8))?
            } else {
                let zero = self.bits128(0)?;
                self.vector_binary(block, unpack, source, zero)?
            };
            halves.push(self.divide_lanes(block, words, d, 8, 16, signed, remainder)?);
        }
        let pack = if signed { PACKSSWBrr } else { PACKUSWBrr };
        self.vector_binary(block, pack, halves[0], *halves.last().expect("a half"))
    }

    /// Extensions and truncations of integer lanes.
    fn vector_integer_cast(&mut self, operation: OperationId, op: GenericOp) -> Result<Selected> {
        let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
        let result = matchers::result_value(self.cx, operation);
        let (target_type, source_type) = (
            matchers::value_type(self.cx, result),
            matchers::value_type(self.cx, source),
        );
        let (Some((target_count, target_element)), Some((source_count, source_element))) =
            (vector_shape(&target_type), vector_shape(&source_type))
        else {
            return Err("Unsupported X86 vector integer cast".into());
        };
        if *source_element == LlvmType::Integer(1) {
            // A compare's mask, at the width of the compare's operands.
            let compare = matchers::defining_op(self.cx, source)
                .filter(|&c| {
                    matches!(
                        GenericOp::from_id(self.cx.opcode(c)),
                        Some(GenericOp::Icmp | GenericOp::Fcmp)
                    )
                })
                .ok_or("a vector mask that no comparison makes")?;
            let operand = matchers::value_type(self.cx, matchers::data_inputs(self.cx, compare)[0]);
            let (_, operand_element) = vector_shape(&operand).ok_or("not a vector")?;
            if element_bits(operand_element)? != element_bits(target_element)? {
                return Err("A vector mask extends to its compare's lane width".into());
            }
            return Ok(Selected::Value(self.select_mask(compare)?));
        }
        let (LlvmType::Integer(_), LlvmType::Integer(_)) = (target_element, source_element) else {
            return Err("Unsupported X86 vector integer cast".into());
        };
        // An extension in the register takes the low lanes of a source with more lanes; the
        // instructions below extend the low lanes anyway.
        let in_register = matches!(op, GenericOp::ZextInReg | GenericOp::SextInReg);
        if if in_register {
            target_count > source_count
        } else {
            target_count != source_count
        } {
            return Err("Unsupported X86 vector integer cast".into());
        }
        let signed = matches!(op, GenericOp::Sext | GenericOp::SextInReg);
        let (mut width, target_width) =
            (element_bits(source_element)?, element_bits(target_element)?);
        let block = self.parent(operation);
        if vector_bits(&source_type)? == 512 && width > target_width {
            return Ok(Selected::Value(self.truncate_zmm(
                block,
                operation,
                width,
                target_width,
            )?));
        }
        if op == GenericOp::Trunc
            && let Some(saturated) = self.saturating_truncate(operation)?
        {
            return Ok(saturated);
        }
        if width > target_width && self.truncates_natively(&source_type, target_width)? {
            return Ok(Selected::Value(self.truncate_vlx(
                block,
                source,
                width,
                target_width,
            )?));
        }
        let mut result = source;
        if width > target_width {
            let mut top = self.top_bits(operation, source, width, target_width);
            if width == 16
                && target_width == 8
                && top.sign <= 8
                && top.zero < 8
                && self.policy.features.contains(FeatureSSSE3)
            {
                return Ok(Selected::Value(
                    self.truncate_words_to_bytes(block, source)?,
                ));
            }
            if vector_bits(&source_type)? == 256 {
                // The first halving in each half of the YMM register, then the two halves joined
                // into one XMM register; the rest as for 128 bits.
                let (halved, join) = self.halve_lanes(block, source, width, top, true)?;
                result = self.fold_halves(block, join, halved)?;
                width /= 2;
                top = top.halved(width);
                let outer = self.ymm;
                self.ymm = false;
                let truncated = (|| -> Result<ValueId> {
                    while width > target_width {
                        let (halved, join) = self.halve_lanes(block, result, width, top, false)?;
                        result = if width == 64 {
                            halved
                        } else {
                            self.vector_binary(block, join, halved, halved)?
                        };
                        width /= 2;
                        top = top.halved(width);
                    }
                    Ok(result)
                })();
                self.ymm = outer;
                return Ok(self.selected_or_forward(truncated?));
            }
            while width > target_width {
                let (halved, join) = self.halve_lanes(block, result, width, top, false)?;
                result = if width == 64 {
                    halved
                } else {
                    self.vector_binary(block, join, halved, halved)?
                };
                width /= 2;
                top = top.halved(width);
            }
            return Ok(self.selected_or_forward(result));
        }
        if width < target_width && self.policy.features.contains(FeatureSSE41) {
            // pmovsx/pmovzx extend the low lanes to any wider size at once.
            let (mut register, memory) =
                packed_extend_forms(signed, width, target_width).ok_or("a pmovx form")?;
            if !in_register
                && let Some(folded) =
                    self.extend_load(operation, block, memory, width, target_width)?
            {
                return Ok(folded);
            }
            if self.zmm && self.policy.widen_through_ymm && target_width >= 4 * width {
                // Into a YMM register first, then the 512-bit extension of that
                // (`widen_through_ymm`).
                let half = target_width / 2;
                let (first, _) = packed_extend_forms(signed, width, half).ok_or("a pmovx form")?;
                let outer = (self.ymm, self.zmm);
                (self.ymm, self.zmm) = (true, false);
                let widened = self.vector_unary(block, first, "src", result, None);
                (self.ymm, self.zmm) = outer;
                result = widened?;
                register = packed_extend_forms(signed, half, target_width)
                    .ok_or("a pmovx form")?
                    .0;
            }
            return Ok(Selected::Value(
                self.vector_unary(block, register, "src", result, None)?,
            ));
        }
        while width < target_width {
            let zero = self.bits128(0)?;
            let mut high = zero;
            if signed {
                let compare = match width {
                    8 => PCMPGTBrr,
                    16 => PCMPGTWrr,
                    _ => PCMPGTDrr,
                };
                high = self.vector_binary(block, compare, zero, result)?;
            }
            let unpack = match width {
                8 => PUNPCKLBWrr,
                16 => PUNPCKLWDrr,
                _ => PUNPCKLDQrr,
            };
            result = self.vector_binary(block, unpack, result, high)?;
            width *= 2;
        }
        Ok(self.selected_or_forward(result))
    }

    pub(super) fn selected_or_forward(&self, value: ValueId) -> Selected {
        if self.is_selected(value) {
            Selected::Value(value)
        } else {
            Selected::Forward(value)
        }
    }

    /// The [`TopBits`] of what `truncation` truncates, `source`, from `width` to `target_width`
    /// bits: what is known of its bits, and under `nuw` zeros down to the target width, the lanes
    /// being poison otherwise.
    fn top_bits(
        &self,
        truncation: OperationId,
        source: ValueId,
        width: u32,
        target_width: u32,
    ) -> TopBits {
        let known = crate::isel::generic_analysis::known_bits::value_known_bits(
            self.cx,
            Some(self.source),
            source,
            0,
        );
        let mut zero = known.map_or(0, |known| width - known.count_max_active_bits());
        let nuw = crate::mir::generic::Flags::keyword_bit("nuw").expect("nuw");
        if self.cx.opcode(truncation) == GenericOp::Trunc.id()
            && matches!(matchers::generic(self.cx, truncation),
                crate::mir::GenericProps::Cast(cast) if cast.flags.contains(nuw))
        {
            zero = zero.max(width - target_width);
        }
        let sign = crate::isel::generic_analysis::known_bits::value_num_sign_bits(
            self.cx,
            Some(self.source),
            source,
            0,
        );
        TopBits {
            sign: sign.max(zero).max(1),
            zero,
        }
    }

    /// The first step of truncating `width`-bit lanes to half the width in place, and the
    /// instruction that takes the new lanes of two registers into one: qwords move their low
    /// dwords down (`pshufd`), and wider lanes keep their low half as a signed number, which a
    /// signed saturating pack then keeps intact. Lanes with more than half their bits copies of
    /// the sign are such a number already. Lanes whose top half is zero are an unsigned number of
    /// the narrow width and pack unsigned (`packuswb`, SSE4.1's `packusdw`), as LLVM's
    /// truncateVectorWithPACKUS.
    fn halve_lanes(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        width: u32,
        top: TopBits,
        joined: bool,
    ) -> Result<(ValueId, Opcode)> {
        if width == 64 {
            if joined && top.sign > 48 {
                return Ok((value, PACKSSDWrr));
            }
            return Ok((
                self.vector_unary(block, PSHUFDri, "src1", value, Some(0x88))?,
                PUNPCKLQDQrr,
            ));
        }
        let (shift, sign, pack) = if width == 32 {
            (PSLLDri, PSRADri, PACKSSDWrr)
        } else {
            (PSLLWri, PSRAWri, PACKSSWBrr)
        };
        if top.sign > width / 2 {
            return Ok((value, pack));
        }
        if top.zero >= width / 2 && (width == 16 || self.policy.features.contains(FeatureSSE41)) {
            return Ok((value, if width == 16 { PACKUSWBrr } else { PACKUSDWrr }));
        }
        let value = self.vector_unary(block, shift, "src1", value, Some(i128::from(width / 2)))?;
        Ok((
            self.vector_unary(block, sign, "src1", value, Some(i128::from(width / 2)))?,
            pack,
        ))
    }

    /// `pmovsx`/`pmovzx` reading the lanes it extends from memory, where they are a load only it
    /// reads. The memory operand is as wide as the lanes of the whole register, without an
    /// alignment requirement; a load of fewer lanes stays a load of its own.
    fn extend_load(
        &mut self,
        operation: OperationId,
        block: crate::ir::BlockId,
        memory: Opcode,
        width: u32,
        target_width: u32,
    ) -> Result<Option<Selected>> {
        let source = matchers::data_inputs(self.cx, operation)[0];
        let result_type = matchers::value_type(self.cx, matchers::result_value(self.cx, operation));
        let source_type = matchers::value_type(self.cx, source);
        let register_bits = vector_bits(&result_type)?.max(128);
        let (count, _) = vector_shape(&source_type).ok_or("not a vector")?;
        if count as u32 * width < register_bits / target_width * width {
            return Ok(None);
        }
        // The extension is pure: it may go up to the load.
        let fold = Fold {
            hoist_consumer: Some(operation),
            ..Fold::default()
        };
        let Some((load, address)) = self.match_load_address_operand(source, &fold)? else {
            return Ok(None);
        };
        let opcode = self.form(memory)?;
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        let builder = self.with_address(builder, "src", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// `size` bits (128 or 256): zero and all ones by their idioms, others from the function's
    /// constant pool.
    pub fn constant_bits(&mut self, bits: u128, bits_high: u128, size: u32) -> Result<ValueId> {
        self.constant_words(&[bits, bits_high], size)
    }

    /// `size` bits (128, 256 or 512), from the 128-bit `words` low first: zero and all ones by
    /// their idioms (`xorps`, `pcmpeqd` of a register with itself, `vpternlogd` for ZMM), others
    /// loaded from the function's constant pool.
    pub fn constant_words(&mut self, words: &[u128], size: u32) -> Result<ValueId> {
        let entry = self.entry;
        let words: Vec<u128> = (0..size as usize / 128)
            .map(|i| words.get(i).copied().unwrap_or(0))
            .collect();
        let all_ones = words.iter().all(|&w| w == u128::MAX);
        let zero = words.iter().all(|&w| w == 0);
        if zero || all_ones {
            let mut opcode = if zero { V_SET0 } else { V_SETALLONES };
            if size == 256 {
                opcode = ymm_form(opcode)?;
            } else if size == 512 {
                opcode = zmm_form(opcode)?;
            }
            return Ok(self
                .build(MachineBuilder::new(opcode, entry))?
                .result("dst"));
        }
        let name = self.vector_pool_entry(&words, size);
        let opcode = match size {
            128 => MOVUPSrm,
            256 => VMOVUPSYrm,
            _ => VMOVUPSZrm,
        };
        let address = ConstantAddress {
            offset: 0,
            relocation: Relocation::RipRel,
            target: AddressTarget::Symbol(name),
        };
        // The pool never changes, so placement may move the load (the arbitrary state).
        let built = self.build(
            MachineBuilder::new(opcode, entry)
                .state(Input::Empty)
                .address("src", Address::constant(address)),
        )?;
        let arbitrary = self.arbitrary_state();
        self.cx.set_operand(built.empty[0], Some(arbitrary));
        Ok(built.result("dst"))
    }

    /// Intern `size` bits in the constant pool, aligned to their size; the symbol.
    pub(super) fn vector_pool_entry_public(
        &mut self,
        low: u128,
        high: u128,
        size: u32,
    ) -> crate::bytes::ByteString {
        self.vector_pool_entry(&[low, high], size)
    }

    /// Intern `size` bits (128, 256 or 512) in the MIR pool, aligned to their size: 16 bytes for
    /// SSE loads, 32 and 64 for whole cache lines of YMM and ZMM ones.
    fn vector_pool_entry(&mut self, words: &[u128], size: u32) -> crate::bytes::ByteString {
        let words = &words[..size as usize / 128];
        let hex: String = words.iter().rev().map(|w| format!("{w:032x}")).collect();
        let data = self.data;
        let name = crate::x86::legalize::pool_entry_name(
            &self.source.name,
            &format!("v{size}.{hex}"),
            |name| data.is_some_and(|d| d.named_global(name).is_some()),
        );
        // The pool is LLVM IR, which spells the name as the printer does.
        let spelled = crate::mir_print::format_name(&name);
        let prefix = format!("@{spelled} =");
        let known = self.pool_entries.iter().any(|l| l.starts_with(&prefix))
            || self
                .source
                .constant_pool
                .as_deref()
                .is_some_and(|p| p.lines().any(|l| l.trim_start().starts_with(&prefix)));
        if !known {
            let words: Vec<u64> = words
                .iter()
                .flat_map(|half| [*half as u64, (*half >> 64) as u64])
                .collect();
            let lanes: Vec<String> = words.iter().map(|&w| format!("i64 {}", w as i64)).collect();
            self.pool_entries.push(format!(
                "@{spelled} = private unnamed_addr constant <{} x i64> <{}>, align {}",
                words.len(),
                lanes.join(", "),
                size / 8
            ));
        }
        name
    }

    /// Opaque vector constants: zero and undefined lanes, and written-out integer lanes.
    pub(super) fn select_vector_constant(&mut self, operation: OperationId) -> Result<Selected> {
        let result = matchers::result_value(self.cx, operation);
        let ty = matchers::value_type(self.cx, result);
        if matches!(ty, LlvmType::Pointer { .. })
            && let Some(source) = matchers::source(self.cx, result)
            && let Some(crate::mir::DataValue::String(text)) = source.attributes.get("constant")
            && let Some(symbol) = text
                .to_text()
                .trim()
                .strip_prefix("ptr ")
                .filter(|t| t.starts_with("blockaddress("))
        {
            // The address of a block: a RIP-relative `lea` of its label.
            let address = ConstantAddress {
                offset: 0,
                relocation: Relocation::RipRel,
                target: AddressTarget::Symbol(symbol.into()),
            };
            let entry = self.entry;
            let built = self.build(
                MachineBuilder::new(LEA64r, entry).address("src", Address::constant(address)),
            )?;
            return Ok(Selected::Value(built.result("dst")));
        }
        let bits = vector_bits(&ty)?;
        let size = bits.max(128);
        let source = matchers::source(self.cx, result).ok_or("a constant without its text")?;
        let Some(crate::mir::DataValue::String(text)) = source.attributes.get("constant") else {
            return Err("a constant without its text".into());
        };
        let text = text.to_text();
        let rest = text
            .split_once('>')
            .map_or(text.as_str(), |(_, rest)| rest.trim());
        let rest = rest.trim();
        if matches!(rest, "zeroinitializer" | "undef" | "poison") {
            return Ok(Selected::Value(self.constant_bits(0, 0, size)?));
        }
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let Some(inner) = rest.strip_prefix('<').and_then(|r| r.strip_suffix('>')) else {
            return Err("this vector constant is not selected yet".into());
        };
        let mut value = [0u128; 4];
        for (lane, text) in crate::isel::constant_expr::split_top_level(inner)
            .into_iter()
            .enumerate()
            .take(count as usize)
        {
            let Some((_, literal)) = text.trim().split_once(' ') else {
                return Err("a vector lane without a type".into());
            };
            let raw = match element {
                LlvmType::Integer(_) | LlvmType::Pointer { .. } => match literal.trim() {
                    "undef" | "poison" | "null" | "false" => 0,
                    "true" => 1,
                    other => other
                        .parse::<i128>()
                        .map_err(|_| format!("unsupported vector lane {other}"))?,
                },
                LlvmType::Half | LlvmType::BFloat | LlvmType::Float | LlvmType::Double => {
                    match literal.trim() {
                        "undef" | "poison" => 0,
                        other => {
                            let llvm = element.to_llvm().ok_or("a float lane type")?;
                            let llvm = llvm.get();
                            // `f0x…` and `0x…` bit words, `1.5e+00` and `0x1.8p+3` values.
                            crate::llvm_text::floating::parse_floating_bits(llvm, other)
                                .or_else(|| {
                                    crate::llvm_text::floating::parse_value_literal(llvm, other)
                                })
                                .ok_or_else(|| format!("unsupported vector lane {other}"))?
                                as i128
                        }
                    }
                }
                _ => return Err("Unsupported vector constant element".into()),
            };
            let mask = if width == 64 {
                u64::MAX as u128
            } else {
                (1u128 << width) - 1
            };
            let shifted = (raw as u128 & mask) << ((lane as u32 * width) % 128);
            value[(lane as u32 * width / 128) as usize] |= shifted;
        }
        Ok(Selected::Value(self.constant_words(&value, size)?))
    }

    // Loads and stores of vectors.

    /// The moves of a whole vector register or its low lanes, by size in bits.
    pub fn vector_load_opcode(bits: u32) -> Opcode {
        match bits {
            32 => MOVSSrm,
            64 => MOVSDrm,
            128 => MOVUPSrm,
            256 => VMOVUPSYrm,
            _ => VMOVUPSZrm,
        }
    }

    pub fn vector_store_opcode(bits: u32) -> Opcode {
        match bits {
            32 => MOVSSmr,
            64 => MOVSDmr,
            128 => MOVUPSmr,
            256 => VMOVUPSYmr,
            _ => VMOVUPSZmr,
        }
    }

    // Values.

    /// The rule for a value of vector type (or a cast between vectors and scalars), if there is
    /// one: None for everything else, which the scalar rules select (Python's
    /// `_isel_vectors.select_value` behind `_isel_specialized_value`).
    pub(super) fn select_vector_value(
        &mut self,
        operation: OperationId,
    ) -> Result<Option<Selected>> {
        let op = GenericOp::from_id(self.cx.opcode(operation));
        let result = self
            .cx
            .operation(operation)
            .results()
            .iter()
            .copied()
            .find(|&r| self.cx.value(r).ty != Type::State);
        let Some(result) = result else {
            return Ok(None);
        };
        let result_type = matchers::value_type(self.cx, result);
        if op == Some(GenericOp::Constant) {
            return Ok(None);
        }
        if op == Some(GenericOp::Bitcast) {
            let source =
                matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
            if vector_shape(&result_type).is_some()
                || vector_shape(&matchers::value_type(self.cx, source)).is_some()
            {
                return self.vector_bitcast(operation).map(Some);
            }
        }
        if op == Some(GenericOp::ExtractElement) {
            return self.vector_extract(operation).map(Some);
        }
        if vector_shape(&result_type).is_none() {
            return Ok(None);
        }
        vector_bits(&result_type)?;
        match op {
            Some(GenericOp::ShuffleVector) => self.vector_shuffle(operation).map(Some),
            Some(GenericOp::Fneg) => {
                let source =
                    matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                let block = self.parent(operation);
                Ok(Some(Selected::Value(self.sign(block, source, false)?)))
            }
            Some(
                GenericOp::Sitofp
                | GenericOp::Uitofp
                | GenericOp::Fptosi
                | GenericOp::Fptoui
                | GenericOp::Fpext
                | GenericOp::Fptrunc,
            ) => self
                .vector_fp_conversion(operation, op.expect("an operation"))
                .map(Some),
            Some(GenericOp::Shl | GenericOp::Lshr | GenericOp::Ashr) => self
                .packed_shift(operation, op.expect("an operation"))
                .map(Some),
            Some(GenericOp::Mul)
                if element_bits(vector_shape(&result_type).expect("a vector").1)? != 16 =>
            {
                self.vector_multiply(operation).map(Some)
            }
            Some(GenericOp::InsertElement) => self.vector_insert(operation).map(Some),
            Some(GenericOp::Freeze) => {
                // Undef lanes are materialized as zero, so forwarding is stable.
                let source =
                    matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                Ok(Some(Selected::Forward(source)))
            }
            Some(GenericOp::Sdiv | GenericOp::Udiv | GenericOp::Srem | GenericOp::Urem) => Ok(None),
            Some(
                GenericOp::Load
                | GenericOp::BuiltinCall
                | GenericOp::Call
                // Python selects an invoke's value and inline assembly's by their own rules
                // (`_value_invoke`, `_isel_call_value`, `asm_goto_value`), without the vector
                // rules.
                | GenericOp::Invoke
                | GenericOp::InlineAsmCall
                | GenericOp::InlineAsmCallBr
                | GenericOp::Constant
                | GenericOp::Poison
                | GenericOp::Undef
                | GenericOp::Arbitrary
                | GenericOp::Select
                | GenericOp::Gather,
            ) => Ok(None),
            Some(
                GenericOp::Sext
                | GenericOp::Zext
                | GenericOp::Trunc
                | GenericOp::SextInReg
                | GenericOp::ZextInReg,
            ) => self
                .vector_integer_cast(operation, op.expect("an operation"))
                .map(Some),
            Some(
                GenericOp::Add
                | GenericOp::Sub
                | GenericOp::Mul
                | GenericOp::And
                | GenericOp::Or
                | GenericOp::Xor
                | GenericOp::Fadd
                | GenericOp::Fsub
                | GenericOp::Fmul
                | GenericOp::Fdiv,
            ) => self
                .vector_arithmetic(operation, op.expect("an operation"), &result_type)
                .map(Some),
            Some(GenericOp::Ptrtoint | GenericOp::Inttoptr) => {
                // Vector legalization keeps only casts between qword lanes, which are bitcasts.
                let source =
                    matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                Ok(Some(Selected::Forward(source)))
            }
            // A member of a struct a call returns in registers: Python's `extract_value` takes
            // the aggregate's part whatever its type.
            Some(GenericOp::ExtractValue) => self.select_extract_integer(operation).map(Some),
            Some(other) => Err(format!(
                "the vector rule for g.{} is not selected yet",
                other.spelling()
            )),
            None => Err("a vector operation outside the generic dialect".into()),
        }
    }

    fn vector_bitcast(&mut self, operation: OperationId) -> Result<Selected> {
        let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
        let result = matchers::result_value(self.cx, operation);
        let (source_type, target_type) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, result),
        );
        let bits = |ty: &LlvmType| -> Result<u32> {
            match ty {
                LlvmType::Vector { .. } => vector_bits(ty),
                LlvmType::Integer(width @ (32 | 64)) => Ok(*width),
                LlvmType::Float => Ok(32),
                LlvmType::Double => Ok(64),
                _ => Err("Unsupported X86 scalar/vector bitcast type".into()),
            }
        };
        let width = bits(&source_type)?;
        if width != bits(&target_type)? {
            return Err("X86 bitcast requires equal source and destination widths".into());
        }
        let opcode = if matches!(source_type, LlvmType::Integer(_)) {
            if width == 32 {
                MOVDI2PDIrr
            } else {
                MOV64toPQIrr
            }
        } else if matches!(target_type, LlvmType::Integer(_)) {
            if width == 32 {
                MOVPDI2DIrr
            } else {
                MOVPQIto64rr
            }
        } else {
            // Floating scalars and vectors already occupy the low bits of an XMM.
            return Ok(Selected::Forward(source));
        };
        let block = self.parent(operation);
        let built =
            self.build(MachineBuilder::new(opcode, block).reg("src", self.vector_input(source)))?;
        Ok(Selected::Value(built.result("dst")))
    }

    /// Packed arithmetic and logic.
    fn vector_arithmetic(
        &mut self,
        operation: OperationId,
        op: GenericOp,
        ty: &LlvmType,
    ) -> Result<Selected> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let opcode = match op {
            GenericOp::Fadd => {
                if width == 64 {
                    ADDPDrr
                } else {
                    ADDPSrr
                }
            }
            GenericOp::Fsub => {
                if width == 64 {
                    SUBPDrr
                } else {
                    SUBPSrr
                }
            }
            GenericOp::Fmul => {
                if width == 64 {
                    MULPDrr
                } else {
                    MULPSrr
                }
            }
            GenericOp::Fdiv => {
                if width == 64 {
                    DIVPDrr
                } else {
                    DIVPSrr
                }
            }
            GenericOp::And => ANDPSrr,
            GenericOp::Or => ORPSrr,
            GenericOp::Xor => XORPSrr,
            GenericOp::Add => [PADDBrr, PADDWrr, PADDDrr, PADDQrr][[8, 16, 32, 64]
                .iter()
                .position(|&w| w == width)
                .ok_or("lane width")?],
            GenericOp::Mul => PMULLWrr,
            GenericOp::Sub => [PSUBBrr, PSUBWrr, PSUBDrr, PSUBQrr][[8, 16, 32, 64]
                .iter()
                .position(|&w| w == width)
                .ok_or("lane width")?],
            _ => return Err("Unsupported X86 vector arithmetic".into()),
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        if op == GenericOp::Or
            && let Some(blended) = self.blend(operation, &inputs, width)?
        {
            return Ok(Selected::Value(blended));
        }
        if op == GenericOp::Sub
            && width == 64
            && let Some(absolute) = self.blended_abs(operation, &inputs)?
        {
            return Ok(Selected::Value(absolute));
        }
        let block = self.parent(operation);
        if op == GenericOp::And {
            // `~m & b`, as blends of masks have it, is one andnps.
            for (negated, other) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
                if let Some(inner) = self.complemented(negated) {
                    return Ok(Selected::Value(
                        self.vector_binary(block, ANDNPSrr, inner, other)?,
                    ));
                }
            }
        }
        if let Some(ternary) = self.ternary_logic(operation)? {
            return Ok(Selected::Value(ternary));
        }
        if op == GenericOp::Add
            && width == 32
            && let Some(accumulated) = self.word_product_sum(operation)?
        {
            return Ok(Selected::Value(accumulated));
        }
        if let Some(folded) = self.fold_vector_load(operation, op, opcode, block, ty)? {
            return Ok(folded);
        }
        Ok(Selected::Value(
            self.vector_binary(block, opcode, inputs[0], inputs[1])?,
        ))
    }

    /// Fold two Boolean operations when a dying input can be the tied dst (Python
    /// `_ternary_logic`).
    ///
    /// Variable blends and ANDN come first. Both folded operations must disappear, and a leaf
    /// must die here: otherwise a destination copy can erase the instruction saving. The truth
    /// table is independent of lane type; only AVX-512F+VL register forms are needed for XMM/YMM
    /// values.
    fn ternary_logic(&mut self, value: OperationId) -> Result<Option<ValueId>> {
        const BOOLEAN: [GenericOp; 3] = [GenericOp::And, GenericOp::Or, GenericOp::Xor];
        let table = |op: crate::ir::OpId, a: i128, b: i128| {
            if op == GenericOp::And.id() {
                a & b
            } else if op == GenericOp::Or.id() {
                a | b
            } else {
                a ^ b
            }
        };
        let features = &self.policy.features;
        let name = self.cx.opcode(value);
        if !features.contains(FeatureAVX512)
            || (!self.zmm && !features.contains(FeatureVLX))
            || !BOOLEAN.iter().any(|op| op.id() == name)
        {
            return Ok(None);
        }
        let block_of = self.cx.operation(value).block;
        let outer = matchers::data_inputs(self.cx, value);
        for (nested, other) in [(outer[0], outer[1]), (outer[1], outer[0])] {
            let Some(inner) = matchers::defining_op(self.cx, nested) else {
                continue;
            };
            if !BOOLEAN.iter().any(|op| op.id() == self.cx.opcode(inner))
                || self.cx.value(nested).uses().len() != 1
                || self.cx.operation(inner).block != block_of
            {
                continue;
            }
            let inner_inputs = matchers::data_inputs(self.cx, inner);
            if inner_inputs
                .iter()
                .all(|&leaf| self.cx.value_block(leaf) != block_of)
            {
                continue; // Do not hide an operation placement can hoist out.
            }
            let leaves = [inner_inputs[0], inner_inputs[1], other];
            if leaves[0] == leaves[1] || leaves[0] == leaves[2] || leaves[1] == leaves[2] {
                continue; // Leave two-input identities to ordinary simplification.
            }
            // Constants cannot donate a register. An edge or any use outside the folded tree
            // means that the leaf remains live after this operation.
            for tied in leaves {
                let constant =
                    matchers::matches(self.cx, tied, &[GenericOp::Constant, GenericOp::Global]);
                if constant
                    || self.cx.value_block(tied) != block_of
                    || !self.cx.value(tied).uses().iter().all(|&use_| {
                        matches!(self.cx.operand(use_).owner, crate::ir::OperandOwner::Operation(o) if o == inner || o == value)
                    })
                {
                    continue;
                }
                let mut ordered: Vec<ValueId> = std::iter::once(tied)
                    .chain(leaves.iter().copied().filter(|&leaf| leaf != tied))
                    .collect();
                // Preserve a foldable load as src3, the sole memory operand. The access remains
                // exactly one whole register; short vectors must use the register form to avoid
                // widening their read.
                let mut matched = None;
                let ty = matchers::value_type(self.cx, matchers::result_value(self.cx, value));
                if vector_bits(&ty)? >= 128 {
                    for index in [2, 1] {
                        if ordered[index] == tied {
                            continue;
                        }
                        let fold = Fold {
                            hoist_consumer: Some(value),
                            hoist_inputs: Some(ordered.clone()),
                            absorbed: vec![inner],
                            ..Fold::default()
                        };
                        if let Some(candidate) =
                            self.match_load_address_operand(ordered[index], &fold)?
                        {
                            ordered.swap(index, 2);
                            matched = Some(candidate);
                            break;
                        }
                    }
                }
                let code = |leaf: ValueId| -> i128 {
                    let position = ordered.iter().position(|&o| o == leaf).expect("a leaf");
                    [0xF0, 0xCC, 0xAA][position]
                };
                let (a, b, c) = (code(leaves[0]), code(leaves[1]), code(leaves[2]));
                let immediate = table(name, table(self.cx.opcode(inner), a, b), c);
                let opcode = self.form(if matched.is_some() {
                    VPTERNLOGDZ128rmi
                } else {
                    VPTERNLOGDZ128rri
                })?;
                let block = self.parent(value);
                let mut builder = MachineBuilder::new(opcode, block).imm("src4", immediate);
                if let Some((load, _)) = &matched {
                    let state = self.state_input(*load);
                    builder = builder.state(Input::Later(state));
                }
                builder = builder
                    .reg("src1", Input::Later(ordered[0]))
                    .reg("src2", Input::Later(ordered[1]));
                if let Some((_, address)) = &matched {
                    builder = self.with_address(builder, "src3", address, false)?;
                } else {
                    builder = builder.reg("src3", Input::Later(ordered[2]));
                }
                let built = self.build(builder)?;
                if let Some((load, _)) = matched {
                    self.map_state(
                        load,
                        Selected::Value(built.state().expect("the memory form's state")),
                    );
                }
                return Ok(Some(built.result("dst")));
            }
        }
        Ok(None)
    }

    /// Whether every lane of `value` is all ones or all zeros: a compare's mask, logic, integer
    /// casts and shuffles of masks, and constants of such lanes.
    fn is_mask(&self, value: ValueId, depth: u32) -> bool {
        if depth > 8 {
            return false;
        }
        if matchers::is_zeroinitializer(self.cx, value) {
            return true;
        }
        if matchers::matches(self.cx, value, &[GenericOp::Constant]) {
            let ty = matchers::value_type(self.cx, value);
            let Some((_, LlvmType::Integer(bits))) = vector_shape(&ty) else {
                return false;
            };
            let ones = (1u128 << bits) - 1;
            return matchers::int_lanes(self.cx, value).is_some_and(|lanes| {
                lanes
                    .iter()
                    .all(|l| matches!(l, matchers::IntLane::Value(v) if *v == 0 || *v == ones))
            });
        }
        let Some(owner) = matchers::defining_op(self.cx, value) else {
            return false;
        };
        match GenericOp::from_id(self.cx.opcode(owner)) {
            Some(GenericOp::Sext | GenericOp::Trunc) => {
                let source =
                    matchers::operand_value(self.cx, self.cx.operation(owner).operands()[0]);
                let source_type = matchers::value_type(self.cx, source);
                if matches!(vector_shape(&source_type), Some((_, LlvmType::Integer(1)))) {
                    return true;
                }
                self.is_mask(source, depth + 1)
            }
            Some(GenericOp::And | GenericOp::Or | GenericOp::Xor) => {
                matchers::data_inputs(self.cx, owner)
                    .into_iter()
                    .all(|v| self.is_mask(v, depth + 1))
            }
            Some(GenericOp::ShuffleVector) => matchers::data_inputs(self.cx, owner)
                .into_iter()
                .take(2)
                .all(|v| matchers::is_undef_or_poison(self.cx, v) || self.is_mask(v, depth + 1)),
            _ => false,
        }
    }

    /// `x` where `value` is `x ^ -1` of vector lanes.
    fn complemented(&self, value: ValueId) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Xor]) {
            return None;
        }
        let inputs = matchers::data_inputs(self.cx, matchers::defining_op(self.cx, value)?);
        for (x, ones) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
            if !matchers::matches(self.cx, ones, &[GenericOp::Constant]) {
                continue;
            }
            let ty = matchers::value_type(self.cx, ones);
            let Some((_, LlvmType::Integer(bits))) = vector_shape(&ty) else {
                continue;
            };
            let all = (1u128 << bits) - 1;
            let lanes = matchers::int_lanes(self.cx, ones);
            if lanes.is_some_and(|l| {
                l.iter()
                    .all(|l| matches!(l, matchers::IntLane::Value(v) if *v == all))
            }) {
                return Some(x);
            }
        }
        None
    }

    /// `(x ^ s) - s` of qword lanes, `s` the sign `x >> 63` (how legalization expands `llvm.abs`),
    /// as `0 - x` and `x` blended on the sign bit of `x`, with SSE4.1.
    fn blended_abs(
        &mut self,
        operation: OperationId,
        inputs: &[ValueId],
    ) -> Result<Option<ValueId>> {
        if self.zmm || !self.policy.features.contains(FeatureSSE41) {
            return Ok(None);
        }
        let (flipped, sign) = (inputs[0], inputs[1]);
        if !(matchers::matches(self.cx, flipped, &[GenericOp::Xor])
            && matchers::matches(self.cx, sign, &[GenericOp::Ashr]))
        {
            return Ok(None);
        }
        let sign_inputs = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, sign).expect("an ashr"),
        );
        let (x, count) = (sign_inputs[0], sign_inputs[1]);
        let flipped_inputs = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, flipped).expect("an xor"),
        );
        if self.splat_lane(count) != Some(63)
            || !flipped_inputs.contains(&sign)
            || !flipped_inputs.contains(&x)
        {
            return Ok(None);
        }
        let block = self.parent(operation);
        let zero = self.bits128(0)?;
        let negated = self.vector_binary(block, PSUBQrr, zero, x)?;
        if self.policy.features.contains(FeatureAVX) {
            let opcode = self.form(VBLENDVPDrrr)?;
            let (first, third) = (self.vector_input(x), self.vector_input(x));
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", first)
                    .reg("src2", Input::Now(negated))
                    .reg("src3", third),
            )?;
            return Ok(Some(built.result("dst")));
        }
        // The allocator cannot give one value both XMM0 and the tied operand, so the mask is a
        // copy.
        let mask = self.register_move(block, MOVAPSrr, x)?;
        let first = self.vector_input(x);
        let built = self.build(
            MachineBuilder::new(BLENDVPDrr0, block)
                .reg("xmm0", Input::Now(mask))
                .reg("src1", first)
                .reg("src2", Input::Now(negated)),
        )?;
        Ok(Some(built.result("dst")))
    }

    /// `(m & a) | (~m & b)` under a mask m as one blend: `blendvps` and `blendvpd` for dword and
    /// qword lanes, `pblendvb` otherwise, with SSE4.1 (the mask in XMM0) or their VEX forms.
    /// The bitwise expansion of an exact FP min/max select, still in XMM (Python
    /// `_blended_minmax`).
    fn blended_minmax(
        &mut self,
        block: crate::ir::BlockId,
        mask: ValueId,
        true_value: ValueId,
        false_value: ValueId,
    ) -> Result<Option<ValueId>> {
        if !matchers::matches(self.cx, mask, &[GenericOp::Sext]) {
            return Ok(None);
        }
        let compare = matchers::input_value(self.cx, mask, 0);
        if !matchers::matches(self.cx, compare, &[GenericOp::Fcmp]) {
            return Ok(None);
        }
        // Vector-mask lowering bitcasts the selected FP arms to integer lanes.
        let unbitcast = |value: ValueId| {
            if matchers::matches(self.cx, value, &[GenericOp::Bitcast]) {
                matchers::input_value(self.cx, value, 0)
            } else {
                value
            }
        };
        let (true_value, false_value) = (unbitcast(true_value), unbitcast(false_value));
        let ty = matchers::value_type(self.cx, true_value);
        let Some((_, element)) = vector_shape(&ty) else {
            return Ok(None);
        };
        let element = element.clone();
        if !matches!(element, LlvmType::Float | LlvmType::Double)
            || matchers::value_type(self.cx, false_value) != ty
        {
            return Ok(None);
        }
        let compare = matchers::defining_op(self.cx, compare).expect("a comparison");
        let Some((minimum, first, second)) =
            super::fcmp::minmax_operands(self.cx, compare, true_value, false_value)
        else {
            return Ok(None);
        };
        let opcode = match (element == LlvmType::Float, minimum) {
            (true, true) => MINPSrr,
            (true, false) => MAXPSrr,
            (false, true) => MINPDrr,
            (false, false) => MAXPDrr,
        };
        Ok(Some(self.vector_binary(block, opcode, first, second)?))
    }

    fn blend(
        &mut self,
        operation: OperationId,
        inputs: &[ValueId],
        width: u32,
    ) -> Result<Option<ValueId>> {
        let features = &self.policy.features;
        let sse41 = features.contains(FeatureSSE41);
        let avx = features.contains(FeatureAVX);
        let (legacy, vex) = match width {
            32 => (BLENDVPSrr0, VBLENDVPSrrr),
            64 => (BLENDVPDrr0, VBLENDVPDrrr),
            _ => (PBLENDVBrr0, VPBLENDVBrrr),
        };
        let (x, y) = (inputs[0], inputs[1]);
        for (taken, other) in [(x, y), (y, x)] {
            let (Some(taken_op), Some(other_op)) = (
                matchers::defining_op(self.cx, taken)
                    .filter(|_| matchers::matches(self.cx, taken, &[GenericOp::And])),
                matchers::defining_op(self.cx, other)
                    .filter(|_| matchers::matches(self.cx, other, &[GenericOp::And])),
            ) else {
                continue;
            };
            let taken_inputs = matchers::data_inputs(self.cx, taken_op);
            let other_inputs = matchers::data_inputs(self.cx, other_op);
            for (m, a) in [
                (taken_inputs[0], taken_inputs[1]),
                (taken_inputs[1], taken_inputs[0]),
            ] {
                for (not_m, b) in [
                    (other_inputs[0], other_inputs[1]),
                    (other_inputs[1], other_inputs[0]),
                ] {
                    if self.complemented(not_m) != Some(m) || !self.is_mask(m, 0) {
                        continue;
                    }
                    let block = self.parent(operation);
                    if let Some(minmax) = self.blended_minmax(block, m, a, b)? {
                        return Ok(Some(minmax));
                    }
                    if !sse41 {
                        return Ok(None);
                    }
                    let ty =
                        matchers::value_type(self.cx, matchers::result_value(self.cx, operation));
                    if let Some(masked) = self.masked_blend(block, m, a, b, &ty)? {
                        return Ok(Some(masked));
                    }
                    if self.zmm {
                        // No variable blend of ZMM registers takes lanes: the logic as it is,
                        // or `vpternlog`.
                        return Ok(None);
                    }
                    let built = if avx {
                        let opcode = self.form(vex)?;
                        let (b, a, m) = (
                            self.vector_input(b),
                            self.vector_input(a),
                            self.vector_input(m),
                        );
                        self.build(
                            MachineBuilder::new(opcode, block)
                                .reg("src1", b)
                                .reg("src2", a)
                                .reg("src3", m),
                        )?
                    } else {
                        let (m, b, a) = (
                            self.vector_input(m),
                            self.vector_input(b),
                            self.vector_input(a),
                        );
                        self.build(
                            MachineBuilder::new(legacy, block)
                                .reg("xmm0", m)
                                .reg("src1", b)
                                .reg("src2", a),
                        )?
                    };
                    return Ok(Some(built.result("dst")));
                }
            }
        }
        Ok(None)
    }

    /// `opcode` with its second operand read from memory, if a load folds there. Only whole
    /// registers: the memory operand reads 16 bytes, or 32 in the 256-bit form.
    fn fold_vector_load(
        &mut self,
        operation: OperationId,
        op: GenericOp,
        opcode: Opcode,
        block: crate::ir::BlockId,
        ty: &LlvmType,
    ) -> Result<Option<Selected>> {
        let commutative = matches!(
            op,
            GenericOp::Fadd
                | GenericOp::Fmul
                | GenericOp::Add
                | GenericOp::Mul
                | GenericOp::And
                | GenericOp::Or
                | GenericOp::Xor
        );
        let inputs = matchers::data_inputs(self.cx, operation);
        self.fold_binary_load(
            block,
            opcode,
            inputs[0],
            inputs[1],
            commutative,
            vector_bits(ty)?,
        )
    }

    /// Whole-register reads folded into arithmetic or a comparison, which specifies the width of
    /// its inputs.
    pub(super) fn fold_binary_load(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
        memory_bits: u32,
    ) -> Result<Option<Selected>> {
        self.fold_binary_load_hoisting(block, opcode, lhs, rhs, commutative, memory_bits, None)
    }

    /// [`Selector::fold_binary_load`] for `hoist`, a pure consumer whose only ordered effect after
    /// folding is the original load (Python's `hoist=True`).
    // Python's keyword arguments.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn fold_binary_load_hoisting(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
        memory_bits: u32,
        hoist: Option<OperationId>,
    ) -> Result<Option<Selected>> {
        let Some(&(_, memory)) = PACKED_MEMORY_FORMS.iter().find(|(from, _)| *from == opcode)
        else {
            return Ok(None);
        };
        if memory_bits < 128 {
            return Ok(None);
        }
        let memory = self.form(memory)?;
        let fold = Fold {
            hoist_consumer: hoist,
            ..Fold::default()
        };
        let (lhs, matched) = self.match_binary_load_aligned(lhs, rhs, commutative, &fold)?;
        let Some((load, address)) = matched else {
            return Ok(None);
        };
        let state = self.state_input(load);
        let builder = MachineBuilder::new(memory, block)
            .state(Input::Later(state))
            .reg("src1", Input::Later(lhs));
        let builder = self.with_address(builder, "src2", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// `llvm.x86.pclmulqdq(a, b, imm)`, `.256` and `.512`: in each 128-bit lane the carry-less product of
    /// the qword of `a` that bit 0 of `imm` selects and that of `b` bit 4 selects. PCLMULQDQ needs
    /// the `pclmul` feature, the YMM form `vpclmulqdq`, as LLVM's patterns do. A load of either
    /// operand that only the call reads is the memory operand, the first with the selector's
    /// halves exchanged; SSE's form needs it 16-byte aligned.
    fn carryless_multiply(
        &mut self,
        call: OperationId,
        name: &str,
        arguments: &[ValueId],
        block: crate::ir::BlockId,
        return_type: &LlvmType,
        bits: u32,
    ) -> Result<ValueId> {
        let (a, b, selector) = (arguments[0], arguments[1], arguments[2]);
        let immediate = matchers::int_constant(self.cx, selector).cloned();
        let Some(immediate) = immediate.filter(|_| {
            vector_bits(return_type).ok() == Some(bits)
                && [a, b]
                    .iter()
                    .all(|&v| matchers::value_type(self.cx, v) == *return_type)
        }) else {
            return Err(format!("Invalid vector intrinsic: {name}"));
        };
        let (feature, spelling) = if bits == 128 {
            (crate::x86::features::FeaturePCLMUL, "pclmul")
        } else {
            (crate::x86::features::FeatureVPCLMULQDQ, "vpclmulqdq")
        };
        if !self.policy.features.contains(feature) {
            return Err(format!("{name} requires the {spelling} target feature"));
        }
        if bits == 512
            && !self
                .policy
                .features
                .contains(crate::x86::features::FeatureAVX512)
        {
            return Err(format!("{name} requires the avx512f target feature"));
        }
        let modulus = num_bigint::BigInt::from(256);
        let mut immediate =
            i128::try_from(((immediate % &modulus) + &modulus) % &modulus).expect("a byte");
        // LLVM's x86 intrinsics are not `speculatable`: the call stays in the state chain, and
        // the fold moves it to the load's state.
        let fold = Fold {
            hoist_consumer: Some(call),
            ..Fold::default()
        };
        let mut matched = self.foldable_vector_load_with(b, &fold)?;
        let mut first = a;
        let independent = match &matched {
            Some((load, _)) => self.is_independent_load(*load),
            None => true,
        };
        if independent && let Some(other) = self.foldable_vector_load_with(a, &fold)? {
            let take = match &matched {
                None => true,
                Some(_) => !self.is_independent_load(other.0),
            };
            if take {
                first = b;
                matched = Some(other);
                // LLVM's PCLMULCommuteImm: bit 0 picks the qword of the first, bit 4 that of
                // the second.
                immediate = ((immediate >> 4) | (immediate << 4)) & 0xFF;
            }
        }
        let Some((load, address)) = matched else {
            return self.vector_binary_imm(block, PCLMULQDQrri, a, b, immediate);
        };
        let opcode = self.form(PCLMULQDQrmi)?;
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block)
            .imm("src3", immediate)
            .state(Input::Later(state))
            .reg("src1", Input::Later(first));
        let builder = self.with_address(builder, "src2", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(built.result("dst"))
    }

    /// An AES-NI intrinsic ([`aes_instruction`]): AESENC, AESENCLAST, AESDEC and AESDECLAST of a
    /// state and a round key, AESIMC of a round key and AESKEYGENASSIST of one with its round
    /// constant, with the `aes` feature as in LLVM. The 256-bit rounds are VAES's YMM forms, which
    /// need the `vaes` feature. A load of the round key, or of the single operand, that only the
    /// call reads is the memory operand; the state is no operand of a memory form, as LLVM does
    /// not commute them. SSE folds only a load aligned to 16 bytes.
    #[allow(clippy::too_many_arguments)] // the intrinsic's parts, as the other selections take them
    fn aes(
        &mut self,
        call: OperationId,
        name: &str,
        arguments: &[ValueId],
        block: crate::ir::BlockId,
        return_type: &LlvmType,
        (register, bits, memory, operands, has_immediate): (Opcode, u32, Opcode, usize, bool),
    ) -> Result<ValueId> {
        let mut immediate = None;
        let mut vectors = arguments;
        if has_immediate {
            let Some((selector, rest)) = arguments.split_last() else {
                return Err(format!("Invalid vector intrinsic: {name}"));
            };
            vectors = rest;
            let Some(value) = matchers::int_constant(self.cx, *selector) else {
                return Err(format!("Invalid vector intrinsic: {name}"));
            };
            let modulus = num_bigint::BigInt::from(256);
            immediate =
                Some(i128::try_from(((value % &modulus) + &modulus) % &modulus).expect("a byte"));
        }
        if vector_bits(return_type).ok() != Some(bits)
            || vectors.len() != operands
            || vectors
                .iter()
                .any(|&v| matchers::value_type(self.cx, v) != *return_type)
        {
            return Err(format!("Invalid vector intrinsic: {name}"));
        }
        let (feature, spelling) = if bits == 128 {
            (crate::x86::features::FeatureAES, "aes")
        } else {
            (crate::x86::features::FeatureVAES, "vaes")
        };
        if !self.policy.features.contains(feature) {
            return Err(format!("{name} requires the {spelling} target feature"));
        }
        if bits == 512
            && !self
                .policy
                .features
                .contains(crate::x86::features::FeatureAVX512)
        {
            return Err(format!("{name} requires the avx512f target feature"));
        }
        let unary = vectors.len() == 1;
        let fold = Fold {
            hoist_consumer: Some(call),
            ..Fold::default()
        };
        let Some((load, address)) =
            self.foldable_vector_load_with(vectors[vectors.len() - 1], &fold)?
        else {
            if unary {
                return self.vector_unary(block, register, "src1", vectors[0], immediate);
            }
            return self.vector_binary(block, register, vectors[0], vectors[1]);
        };
        let opcode = self.form(memory)?;
        let mut builder = MachineBuilder::new(opcode, block);
        if let Some(immediate) = immediate {
            builder = builder.imm("src2", immediate);
        }
        builder = builder.state(Input::Later(self.state_input(load)));
        let builder = if unary {
            self.with_address(builder, "src1", &address, false)?
        } else {
            let builder = builder.reg("src1", Input::Later(vectors[0]));
            self.with_address(builder, "src2", &address, false)?
        };
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(built.result("dst"))
    }

    /// `llvm.x86.avx512.pternlog.{d,q}.{128,256,512}(a, b, c, imm)`: each bit of the result is
    /// bit `a << 2 | b << 1 | c` of `imm`, VPTERNLOG with AVX-512F and VL as in LLVM. A load only
    /// the call reads is the memory operand, the third: one of `a` or `b` takes its place, the
    /// truth table permuted to match, as LLVM's patterns do. Those of 512 bits only in a graph of
    /// ZMM pieces (`x86/wide_intrinsics.rs` splits the others).
    fn ternary_logic_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
        arguments: &[ValueId],
        block: crate::ir::BlockId,
        return_type: &LlvmType,
        bits: u32,
    ) -> Result<ValueId> {
        let mut operands = arguments[..3].to_vec();
        let table = matchers::int_constant(self.cx, arguments[3]).cloned();
        let Some(table) = table.filter(|_| {
            vector_bits(return_type).ok() == Some(bits)
                && operands
                    .iter()
                    .all(|&v| matchers::value_type(self.cx, v) == *return_type)
        }) else {
            return Err(format!("Invalid vector intrinsic: {name}"));
        };
        let features = &self.policy.features;
        if !features.contains(crate::x86::features::FeatureAVX512) {
            return Err(format!("{name} requires the avx512f target feature"));
        }
        if bits < 512 && !features.contains(crate::x86::features::FeatureVLX) {
            return Err(format!("{name} requires the avx512vl target feature"));
        }
        let modulus = num_bigint::BigInt::from(256);
        let mut table = u8::try_from(((table % &modulus) + &modulus) % &modulus).expect("a byte");
        let parts: Vec<&str> = name.split('.').collect();
        let (register, memory) = match (parts[parts.len() - 2], bits) {
            ("d", 128) => (VPTERNLOGDZ128rri, VPTERNLOGDZ128rmi),
            ("q", 128) => (VPTERNLOGQZ128rri, VPTERNLOGQZ128rmi),
            ("d", 256) => (VPTERNLOGDZ256rri, VPTERNLOGDZ256rmi),
            ("q", 256) => (VPTERNLOGQZ256rri, VPTERNLOGQZ256rmi),
            ("d", _) => (VPTERNLOGDZrri, VPTERNLOGDZrmi),
            _ => (VPTERNLOGQZrri, VPTERNLOGQZrmi),
        };
        let mut matched = None;
        // The third operand as it is, else the second or the first in its place.
        for order in [[0, 1, 2], [0, 2, 1], [1, 2, 0]] {
            let ordered: Vec<ValueId> = order.iter().map(|&i| operands[i]).collect();
            let fold = Fold {
                hoist_consumer: Some(call),
                hoist_inputs: Some(ordered.clone()),
                ..Fold::default()
            };
            if let Some(found) = self.match_load_address_operand(ordered[2], &fold)? {
                matched = Some(found);
                operands = ordered;
                table = permuted_table(table, order);
                break;
            }
        }
        let opcode = if matched.is_none() { register } else { memory };
        let mut builder = MachineBuilder::new(opcode, block).imm("src4", i128::from(table));
        if let Some((load, _)) = &matched {
            builder = builder.state(Input::Later(self.state_input(*load)));
        }
        builder = builder
            .reg("src1", Input::Later(operands[0]))
            .reg("src2", Input::Later(operands[1]));
        let Some((load, address)) = matched else {
            let built = self.build(builder.reg("src3", Input::Later(operands[2])))?;
            return Ok(built.result("dst"));
        };
        let builder = self.with_address(builder, "src3", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(
            load,
            Selected::Value(built.state().expect("the memory form's state")),
        );
        Ok(built.result("dst"))
    }

    /// A load of a whole vector that the one instruction reading it can do: SSE requires a
    /// 16-byte aligned memory operand, the VEX forms (AVX functions) do not.
    pub(super) fn foldable_vector_load_with(
        &mut self,
        value: ValueId,
        fold: &Fold,
    ) -> Result<Option<(OperationId, super::address::AddressMatch)>> {
        let Some((load, address)) = self.match_load_address_operand(value, fold)? else {
            return Ok(None);
        };
        if !self.policy.features.contains(FeatureAVX) {
            let aligned = matches!(matchers::generic(self.cx, load), crate::mir::GenericProps::Load(l) if l.align >= 16);
            if !aligned {
                return Ok(None);
            }
        }
        Ok(Some((load, address)))
    }

    /// [`Selector::match_binary_load`] with the alignment rule of whole vector loads.
    fn match_binary_load_aligned(
        &mut self,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
        fold: &Fold,
    ) -> Result<(ValueId, Option<(OperationId, super::address::AddressMatch)>)> {
        let matched = self.foldable_vector_load_with(rhs, fold)?;
        let rhs_independent = match &matched {
            Some((load, _)) => self.is_independent_load(*load),
            None => false,
        };
        if commutative
            && (matched.is_none() || rhs_independent)
            && let Some((load, address)) = self.foldable_vector_load_with(lhs, fold)?
            && (matched.is_none() || !self.is_independent_load(load))
        {
            return Ok((rhs, Some((load, address))));
        }
        Ok((lhs, matched))
    }
}

/// The truth table `table` of operands a, b, c (bit `a << 2 | b << 1 | c`) for the operands
/// `order` names in their place: `order[i]` is the operand that comes to stand at position i.
fn permuted_table(table: u8, order: [usize; 3]) -> u8 {
    let mut result = 0;
    for index in 0..8u8 {
        let new = [(index >> 2) & 1, (index >> 1) & 1, index & 1];
        let mut old = [0u8; 3];
        for (position, &original) in order.iter().enumerate() {
            old[original] = new[position];
        }
        if table >> (old[0] << 2 | old[1] << 1 | old[2]) & 1 != 0 {
            result |= 1 << index;
        }
    }
    result
}

#[cfg(test)]
mod ternary_logic_tests {
    use super::permuted_table;

    /// The permuted table computes the same function of the operands in their new places.
    #[test]
    fn permuted_tables_agree() {
        for table in 0..=255u8 {
            for order in [
                [0, 1, 2],
                [0, 2, 1],
                [1, 0, 2],
                [1, 2, 0],
                [2, 0, 1],
                [2, 1, 0],
            ] {
                let permuted = permuted_table(table, order);
                for bits in 0..8u8 {
                    let values = [(bits >> 2) & 1, (bits >> 1) & 1, bits & 1];
                    let placed = [values[order[0]], values[order[1]], values[order[2]]];
                    let index = placed[0] << 2 | placed[1] << 1 | placed[2];
                    assert_eq!(permuted >> index & 1, table >> bits & 1);
                }
            }
        }
    }
}
