//! Packed shifts and multiplies of integer lanes (Python's `_packed_shift`, `_variable_shift`,
//! `_lane_shift`, `_multiply`, `scalar_splat` and the known-bits of `integer_multiply.py`).
use super::vectors::{element_bits, two_shifts, vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, LlvmType};
use crate::x86::builder::MachineBuilder;
use crate::x86::features::{
    FeatureAVX2, FeatureAVX512, FeatureAVXVNNI, FeatureBWI, FeatureDQI, FeatureSSE41, FeatureSSSE3,
    FeatureVLX, FeatureVNNI, TuningFastDPWSSD, TuningFastImmVectorShift, TuningSlowPMADDWD,
    TuningSlowPMULLD,
};
use crate::x86::instructions::*;

/// How deep the known-bits walks look through operands.
const KNOWN_BITS_DEPTH: u32 = 6;

impl Selector<'_> {
    /// The lanes of a constant integer vector as signed numbers, none for another value.
    pub(super) fn signed_lanes_public(&self, value: ValueId) -> Option<Vec<i128>> {
        self.signed_lanes(value)
    }

    fn signed_lanes(&self, value: ValueId) -> Option<Vec<i128>> {
        if !matchers::matches(self.cx, value, &[GenericOp::Constant]) {
            return None;
        }
        let width = self.lane_width(value)?;
        let lanes = matchers::int_lanes(self.cx, value)?;
        lanes
            .into_iter()
            .map(|l| match l {
                matchers::IntLane::Value(v) => {
                    let v = v as i128;
                    Some(if v >= 1i128 << (width - 1) {
                        v - (1i128 << width)
                    } else {
                        v
                    })
                }
                _ => None,
            })
            .collect()
    }

    fn lane_width(&self, value: ValueId) -> Option<u32> {
        match vector_shape(&matchers::value_type(self.cx, value)) {
            Some((_, LlvmType::Integer(bits))) => Some(*bits),
            _ => None,
        }
    }

    fn shift_counts(&self, value: ValueId, width: u32) -> Option<Vec<i128>> {
        let counts = self.signed_lanes(value)?;
        counts
            .iter()
            .all(|&c| 0 <= c && c < i128::from(width))
            .then_some(counts)
    }

    /// How many of the high bits of every lane of `value` are known to equal its sign bit.
    pub(super) fn vector_sign_bits(&self, value: ValueId, depth: u32) -> u32 {
        let Some(width) = self.lane_width(value) else {
            return 1;
        };
        if let Some(lanes) = self.signed_lanes(value) {
            return lanes
                .iter()
                .map(|&l| {
                    width + 1
                        - (if l >= 0 { l } else { !l })
                            .checked_ilog2()
                            .map_or(0, |b| b + 1)
                })
                .min()
                .unwrap_or(1);
        }
        let Some(operation) = matchers::defining_op(self.cx, value) else {
            return 1;
        };
        if depth > KNOWN_BITS_DEPTH {
            return 1;
        }
        let Some(op) = GenericOp::from_id(self.cx.opcode(operation)) else {
            return 1;
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        let source = inputs.first().and_then(|&i| self.lane_width(i));
        match op {
            GenericOp::Sext if source.is_some() => {
                width - source.expect("a source") + self.vector_sign_bits(inputs[0], depth + 1)
            }
            GenericOp::Zext if source.is_some_and(|s| s < width) => {
                width - source.expect("a source") + self.vector_zero_bits(inputs[0], depth + 1)
            }
            GenericOp::Ashr | GenericOp::Lshr | GenericOp::Shl => {
                let Some(counts) = self.shift_counts(inputs[1], width) else {
                    return 1;
                };
                match op {
                    GenericOp::Shl => {
                        let most = *counts.iter().max().expect("counts") as u32;
                        1.max(
                            self.vector_sign_bits(inputs[0], depth + 1)
                                .saturating_sub(most),
                        )
                    }
                    GenericOp::Lshr => 1.max(self.vector_zero_bits(value, depth)),
                    _ => {
                        let least = *counts.iter().min().expect("counts") as u32;
                        width.min(self.vector_sign_bits(inputs[0], depth + 1) + least)
                    }
                }
            }
            GenericOp::Add | GenericOp::Sub => 1.max(
                inputs
                    .iter()
                    .map(|&v| self.vector_sign_bits(v, depth + 1))
                    .min()
                    .unwrap_or(1)
                    .saturating_sub(1),
            ),
            GenericOp::And | GenericOp::Or | GenericOp::Xor => inputs
                .iter()
                .map(|&v| self.vector_sign_bits(v, depth + 1))
                .min()
                .unwrap_or(1),
            _ => 1,
        }
    }

    /// How many of the high bits of every lane of `value` are known to be zero.
    pub(super) fn vector_zero_bits(&self, value: ValueId, depth: u32) -> u32 {
        let Some(width) = self.lane_width(value) else {
            return 0;
        };
        if let Some(lanes) = self.signed_lanes(value) {
            return lanes
                .iter()
                .map(|&l| {
                    if l >= 0 {
                        width - (l.checked_ilog2().map_or(0, |b| b + 1))
                    } else {
                        0
                    }
                })
                .min()
                .unwrap_or(0);
        }
        let Some(operation) = matchers::defining_op(self.cx, value) else {
            return 0;
        };
        if depth > KNOWN_BITS_DEPTH {
            return 0;
        }
        let Some(op) = GenericOp::from_id(self.cx.opcode(operation)) else {
            return 0;
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        let source = inputs.first().and_then(|&i| self.lane_width(i));
        match op {
            GenericOp::Zext if source.is_some() => {
                width - source.expect("a source") + self.vector_zero_bits(inputs[0], depth + 1)
            }
            GenericOp::Sext if source.is_some() => {
                let known = self.vector_zero_bits(inputs[0], depth + 1);
                if known > 0 {
                    width - source.expect("a source") + known
                } else {
                    0
                }
            }
            GenericOp::Lshr | GenericOp::Ashr => {
                let counts = self.shift_counts(inputs[1], width);
                let known = self.vector_zero_bits(inputs[0], depth + 1);
                match counts {
                    Some(counts) if !(op == GenericOp::Ashr && known == 0) => {
                        width.min(known + *counts.iter().min().expect("counts") as u32)
                    }
                    _ => 0,
                }
            }
            GenericOp::And => inputs
                .iter()
                .map(|&v| self.vector_zero_bits(v, depth + 1))
                .max()
                .unwrap_or(0),
            GenericOp::Or | GenericOp::Xor => inputs
                .iter()
                .map(|&v| self.vector_zero_bits(v, depth + 1))
                .min()
                .unwrap_or(0),
            _ => 0,
        }
    }

    /// The integer every lane of an explicit constant vector holds.
    pub(super) fn splat_lane(&self, value: ValueId) -> Option<i128> {
        if !matchers::matches(self.cx, value, &[GenericOp::Constant])
            || matchers::is_zeroinitializer(self.cx, value)
        {
            return None;
        }
        let lanes = self.signed_lanes(value)?;
        let first = *lanes.first()?;
        lanes.iter().all(|&l| l == first).then_some(first)
    }

    /// One inserted scalar in every defined shuffle lane: a bounded walk through inserts and
    /// shuffles.
    fn scalar_lane(&self, value: ValueId, lane: usize, depth: u32) -> Option<ValueId> {
        if depth == 0 {
            return None;
        }
        if matchers::matches(self.cx, value, &[GenericOp::InsertElement]) {
            let index = matchers::int_constant(self.cx, matchers::input_value(self.cx, value, 2))?;
            if *index == num_bigint::BigInt::from(lane) {
                return Some(matchers::input_value(self.cx, value, 1));
            }
            return self.scalar_lane(matchers::input_value(self.cx, value, 0), lane, depth - 1);
        }
        if !matchers::matches(self.cx, value, &[GenericOp::ShuffleVector]) {
            return None;
        }
        let mask = matchers::vector_mask(self.cx, value)?;
        let index = (*mask.get(lane)?)?;
        let source = matchers::input_value(self.cx, value, 0);
        let (count, _) = vector_shape(&matchers::value_type(self.cx, source))?;
        if index >= count as usize {
            return self.scalar_lane(
                matchers::input_value(self.cx, value, 1),
                index - count as usize,
                depth - 1,
            );
        }
        self.scalar_lane(source, index, depth - 1)
    }

    fn scalar_splat(&self, value: ValueId) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::ShuffleVector]) {
            return None;
        }
        let mask = matchers::vector_mask(self.cx, value)?;
        let mut result: Option<ValueId> = None;
        for (lane, source_lane) in mask.iter().enumerate() {
            if source_lane.is_none() {
                continue;
            }
            let scalar = self.scalar_lane(value, lane, 16)?;
            if result.is_some_and(|r| r != scalar) {
                return None;
            }
            result = Some(scalar);
        }
        result
    }

    fn uniform_shift_opcode(&self, op: GenericOp, width: u32) -> Option<Opcode> {
        let features = &self.policy.features;
        if op == GenericOp::Ashr
            && width == 64
            && features.contains(FeatureAVX512)
            && (self.zmm || features.contains(FeatureVLX))
        {
            return Some(VPSRAQZ128rr);
        }
        Some(match (op, width) {
            (GenericOp::Shl, 16) => PSLLWrr,
            (GenericOp::Shl, 32) => PSLLDrr,
            (GenericOp::Shl, 64) => PSLLQrr,
            (GenericOp::Lshr, 16) => PSRLWrr,
            (GenericOp::Lshr, 32) => PSRLDrr,
            (GenericOp::Lshr, 64) => PSRLQrr,
            (GenericOp::Ashr, 16) => PSRAWrr,
            (GenericOp::Ashr, 32) => PSRADrr,
            _ => return None,
        })
    }

    fn variable_shift_opcode(&self, op: GenericOp, width: u32) -> Option<Opcode> {
        let features = &self.policy.features;
        if features.contains(FeatureAVX2) {
            let found = match (op, width) {
                (GenericOp::Shl, 32) => Some(VPSLLVDrr),
                (GenericOp::Shl, 64) => Some(VPSLLVQrr),
                (GenericOp::Lshr, 32) => Some(VPSRLVDrr),
                (GenericOp::Lshr, 64) => Some(VPSRLVQrr),
                (GenericOp::Ashr, 32) => Some(VPSRAVDrr),
                _ => None,
            };
            if found.is_some() {
                return found;
            }
        }
        if !features.contains(FeatureAVX512) || (!self.zmm && !features.contains(FeatureVLX)) {
            return None;
        }
        if op == GenericOp::Ashr && width == 64 {
            return Some(VPSRAVQZ128rr);
        }
        if width == 16 && features.contains(FeatureBWI) {
            return Some(match op {
                GenericOp::Shl => VPSLLVWZ128rr,
                GenericOp::Lshr => VPSRLVWZ128rr,
                _ => VPSRAVWZ128rr,
            });
        }
        None
    }

    /// `shl`, `lshr` and `ashr` of integer lanes.
    pub(super) fn packed_shift(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
    ) -> Result<Selected> {
        let result = matchers::result_value(self.cx, instruction);
        let ty = matchers::value_type(self.cx, result);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (source, counts) = (inputs[0], inputs[1]);
        let block = self.parent(instruction);
        let count;
        if matchers::is_zeroinitializer(self.cx, counts) {
            count = 0i128;
        } else if matchers::matches(self.cx, counts, &[GenericOp::Constant])
            && self.signed_lanes(counts).is_some()
        {
            let counts_width = self.lane_width(counts).ok_or("lane width")?;
            let amounts: Vec<i128> = self
                .signed_lanes(counts)
                .expect("lanes")
                .into_iter()
                .map(|l| {
                    if l < 0 {
                        l + (1i128 << counts_width)
                    } else {
                        l
                    }
                })
                .collect();
            let mut distinct = amounts.clone();
            distinct.sort_unstable();
            distinct.dedup();
            if distinct.len() != 1 {
                return self.lane_shift(instruction, op, source, &amounts, width, block);
            }
            count = distinct[0];
        } else {
            return self.variable_shift(instruction, op, source, counts, width, block);
        }
        if width == 8 {
            return Ok(Selected::Value(self.byte_shift(
                block,
                op,
                source,
                count.min(8) as u32,
            )?));
        }
        if width == 64 && op == GenericOp::Ashr {
            let count = count.min(63);
            let features = &self.policy.features;
            if features.contains(FeatureAVX512) && (self.zmm || features.contains(FeatureVLX)) {
                return Ok(Selected::Value(self.vector_unary(
                    block,
                    VPSRAQZ128ri,
                    "src1",
                    source,
                    Some(count),
                )?));
            }
            if count == 63 {
                // The sign in every bit: that of the high dwords, as LLVM has it.
                let high = self.vector_unary(block, PSHUFDri, "src1", source, Some(0xF5))?;
                return Ok(Selected::Value(self.vector_unary(
                    block,
                    PSRADri,
                    "src1",
                    high,
                    Some(31),
                )?));
            }
            // No psraq: shift logically, then move the sign down with (x ^ m) - m.
            let logical = self.vector_unary(block, PSRLQri, "src1", source, Some(count))?;
            let lane = 1u128 << (63 - count);
            let sign = self.bits128(lane | lane << 64)?;
            let flipped = self.vector_binary(block, XORPSrr, logical, sign)?;
            return Ok(Selected::Value(
                self.vector_binary(block, PSUBQrr, flipped, sign)?,
            ));
        }
        let opcode = match (op, width) {
            (GenericOp::Shl, 16) => PSLLWri,
            (GenericOp::Shl, 32) => PSLLDri,
            (GenericOp::Shl, 64) => PSLLQri,
            (GenericOp::Lshr, 16) => PSRLWri,
            (GenericOp::Lshr, 32) => PSRLDri,
            (GenericOp::Lshr, 64) => PSRLQri,
            (GenericOp::Ashr, 16) => PSRAWri,
            (GenericOp::Ashr, 32) => PSRADri,
            _ => return Err("Unsupported X86 packed shift lane width".into()),
        };
        // An oversized LLVM shift is poison; any concrete result is permissible.
        Ok(Selected::Value(self.vector_unary(
            block,
            opcode,
            "src1",
            source,
            Some(count.min(i128::from(width))),
        )?))
    }

    /// Keep shared counts in an XMM low qword, independent counts in lanes. MOVD clears the high
    /// count bits. A word scalar needs a zero extension first.
    fn variable_shift(
        &mut self,
        instruction: OperationId,
        op: GenericOp,
        source: ValueId,
        counts: ValueId,
        width: u32,
        block: crate::ir::BlockId,
    ) -> Result<Selected> {
        let scalar = self.scalar_splat(counts);
        let uniform = self.uniform_shift_opcode(op, width);
        if let (Some(mut scalar), Some(uniform)) = (scalar, uniform) {
            if width == 16 {
                scalar = self.register_move(block, MOVZX32rr16, scalar)?;
            }
            let count = self.register_move(
                block,
                if width == 64 {
                    MOV64toPQIrr
                } else {
                    MOVDI2PDIrr
                },
                scalar,
            )?;
            return Ok(Selected::Value(
                self.vector_binary(block, uniform, source, count)?,
            ));
        }
        let variable = self
            .variable_shift_opcode(op, width)
            .ok_or("unsupported variable shift escaped legalization")?;
        if let Some(folded) = self.fold_binary_load(
            block,
            variable,
            source,
            counts,
            false,
            vector_bits(&matchers::value_type(
                self.cx,
                matchers::result_value(self.cx, instruction),
            ))?,
        )? {
            return Ok(folded);
        }
        Ok(Selected::Value(
            self.vector_binary(block, variable, source, counts)?,
        ))
    }

    /// Shifts by a constant count per lane: AVX2's vpsllv/vpsrlv/vpsrav with the counts as a
    /// vector; without it two qword lanes shift each by its count and shufpd takes one from each.
    fn lane_shift(
        &mut self,
        _instruction: OperationId,
        op: GenericOp,
        source: ValueId,
        counts: &[i128],
        width: u32,
        block: crate::ir::BlockId,
    ) -> Result<Selected> {
        let amounts: Vec<i128> = counts.iter().map(|&c| c.min(i128::from(width))).collect();
        if let Some(variable) = self.variable_shift_opcode(op, width) {
            let mut words = [0u128; 4];
            for (i, &a) in amounts.iter().enumerate() {
                let at = i as u32 * width;
                words[(at / 128) as usize] |= (a as u128) << (at % 128);
            }
            let size = self.register_bits();
            let vector = self.constant_words(&words, size)?;
            return Ok(Selected::Value(
                self.vector_binary(block, variable, source, vector)?,
            ));
        }
        if width == 16
            && let Some(multiply) = word_shift_multiply(op, &self.policy.features)
        {
            return Ok(Selected::Value(
                self.multiply_word_shift(block, multiply, source, &amounts)?,
            ));
        }
        if width != 64 || op == GenericOp::Ashr {
            return Err("unsupported lane shift escaped legalization".into());
        }
        let opcode = if op == GenericOp::Shl {
            PSLLQri
        } else {
            PSRLQri
        };
        let low = self.vector_unary(block, opcode, "src1", source, Some(amounts[0]))?;
        let high = self.vector_unary(
            block,
            opcode,
            "src1",
            source,
            Some(*amounts.get(1).unwrap_or(&0)),
        )?;
        Ok(Selected::Value(
            self.vector_binary_imm(block, SHUFPDrri, low, high, 2)?,
        ))
    }

    /// Word shifts by constants: the low or high half of a power-of-two product. A logical right
    /// shift by zero takes the original lane (Python's `_multiply_word_shift`).
    fn multiply_word_shift(
        &mut self,
        block: crate::ir::BlockId,
        multiply: Opcode,
        source: ValueId,
        amounts: &[i128],
    ) -> Result<ValueId> {
        let left = multiply == PMULLWrr;
        let lane_bits = |this: &mut Self, lanes: &mut dyn Iterator<Item = (usize, u128)>| {
            let mut words = [0u128; 4];
            for (i, lane) in lanes {
                let at = i as u32 * 16;
                words[(at / 128) as usize] |= lane << (at % 128);
            }
            let size = this.register_bits();
            this.constant_words(&words, size)
        };
        let factors: Vec<u128> = amounts
            .iter()
            .map(|&amount| {
                if amount < 16 {
                    (1u128 << (if left { amount } else { 16 - amount })) & 0xFFFF
                } else {
                    0
                }
            })
            .collect();
        let vector = lane_bits(self, &mut factors.iter().copied().enumerate())?;
        let product = self.vector_binary(block, multiply, source, vector)?;
        if left {
            return Ok(product);
        }
        let zeros: u64 = amounts
            .iter()
            .enumerate()
            .filter(|&(_, &amount)| amount == 0)
            .map(|(i, _)| 1u64 << i)
            .sum();
        if zeros == 0 {
            return Ok(product);
        }
        if self.policy.features.contains(FeatureSSE41)
            && (!self.ymm || (zeros >> 8) == (zeros & 0xFF))
        {
            return self.vector_binary_imm(
                block,
                PBLENDWrri,
                product,
                source,
                (zeros & 0xFF) as i128,
            );
        }
        let mask = lane_bits(
            self,
            &mut amounts
                .iter()
                .enumerate()
                .filter(|&(_, &amount)| amount == 0)
                .map(|(i, _)| (i, 0xFFFFu128)),
        )?;
        let opcode = self.form(VPBLENDVBrrr)?;
        let (a, b, mask) = (
            self.vector_input(product),
            self.vector_input(source),
            self.vector_input(mask),
        );
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", a)
                .reg("src2", b)
                .reg("src3", mask),
        )?;
        Ok(built.result("dst"))
    }

    /// Bytes multiply as words, as LLVM does: each half widened (the high bytes, garbage or
    /// not, only reach the high byte of a product), pmullw, the low bytes kept and packed back.
    fn byte_multiply(
        &mut self,
        block: crate::ir::BlockId,
        a: ValueId,
        b: ValueId,
    ) -> Result<ValueId> {
        let low_byte = (0..8).fold(0u128, |bits, i| bits | 0xFFu128 << (16 * i));
        let mask = self.bits128(low_byte)?;
        let mut halves = Vec::new();
        for unpack in [PUNPCKLBWrr, PUNPCKHBWrr] {
            let x = self.vector_binary(block, unpack, a, a)?;
            let y = self.vector_binary(block, unpack, b, b)?;
            let product = self.vector_binary(block, PMULLWrr, x, y)?;
            halves.push(self.vector_binary(block, ANDPSrr, product, mask)?);
        }
        self.vector_binary(block, PACKUSWBrr, halves[0], halves[1])
    }

    /// Reverse bits in each integer lane, with a byte-wise GFNI matrix or two PSHUFB nibble
    /// lookups. Wider lanes also reverse their byte order. The same routine handles scalar values
    /// carried in the low XMM bits.
    pub(super) fn reverse_bits(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        use crate::x86::features::FeatureGFNI;
        let mut source = source;
        if width > 8 {
            if self.policy.features.contains(FeatureSSSE3) {
                let size = (width / 8) as usize;
                let mut indices = [0u8; 16];
                for (i, byte) in indices.iter_mut().enumerate() {
                    *byte = (i / size * size + size - 1 - i % size) as u8;
                }
                let constant = self.bits128(u128::from_le_bytes(indices))?;
                source = self.vector_binary(block, PSHUFBrr, source, constant)?;
            } else {
                // GFNI is independently selectable from SSSE3. Reverse bytes with SSE2 swaps of
                // adjacent groups inside each lane.
                for shift in [8u32, 16, 32] {
                    if shift >= width {
                        break;
                    }
                    let group = (1u128 << shift) - 1;
                    let mask = (0..128)
                        .step_by(2 * shift as usize)
                        .fold(0u128, |bits, i| bits | group << i);
                    let mask_value = self.bits128(mask)?;
                    let lo = self.vector_binary(block, PANDrr, source, mask_value)?;
                    let lo =
                        self.vector_unary(block, PSLLQri, "src1", lo, Some(i128::from(shift)))?;
                    let hi =
                        self.vector_unary(block, PSRLQri, "src1", source, Some(i128::from(shift)))?;
                    let mask_value = self.bits128(mask)?;
                    let hi = self.vector_binary(block, PANDrr, hi, mask_value)?;
                    source = self.vector_binary(block, PORrr, lo, hi)?;
                }
            }
        }
        if self.policy.features.contains(FeatureGFNI) {
            let size = if self.ymm { 256 } else { 128 };
            let unit = u64::from_le_bytes([1, 2, 4, 8, 16, 32, 64, 128]);
            let low = u128::from(unit) | u128::from(unit) << 64;
            let name = self.vector_pool_entry_public(low, low, size);
            let mut opcode = GF2P8AFFINEQBrmi;
            if self.ymm
                || self
                    .policy
                    .features
                    .contains(crate::x86::features::FeatureAVX)
            {
                opcode = VGF2P8AFFINEQBrmi;
            }
            let opcode = self.form(opcode)?;
            let address =
                crate::x86::builder::Address::constant(crate::x86::operands::ConstantAddress {
                    offset: 0,
                    relocation: crate::x86::operands::Relocation::RipRel,
                    target: crate::x86::operands::AddressTarget::Symbol(name),
                });
            let input = self.vector_input(source);
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .state(crate::x86::builder::Input::Empty)
                    .reg("src1", input)
                    .address("src2", address)
                    .imm("src3", 0),
            )?;
            // The pool never changes, so placement may move the load (the arbitrary state, made
            // after the instruction that reads it).
            let arbitrary = self.arbitrary_state();
            self.cx.set_operand(built.empty[0], Some(arbitrary));
            return Ok(built.result("dst"));
        }
        let mask = self.splat_bytes(0x0F)?;
        let lo = self.vector_binary(block, PANDrr, source, mask)?;
        let hi = self.vector_unary(block, PSRLWri, "src1", source, Some(4))?;
        let hi = self.vector_binary(block, PANDrr, hi, mask)?;
        let table = [0u8, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15];
        let low_table = self.bits128(u128::from_le_bytes(table))?;
        let mut shifted = [0u8; 16];
        for (i, byte) in shifted.iter_mut().enumerate() {
            *byte = table[i] << 4;
        }
        let high_table = self.bits128(u128::from_le_bytes(shifted))?;
        let lo = self.vector_binary(block, PSHUFBrr, high_table, lo)?;
        let hi = self.vector_binary(block, PSHUFBrr, low_table, hi)?;
        self.vector_binary(block, PORrr, lo, hi)
    }

    /// A vector `llvm.fshl` or `llvm.fshr` in the form `funnel_shift_form()` chooses: a rotate
    /// instruction, or two shifts by an immediate and an OR. None takes it apart lane by lane.
    pub(super) fn vector_funnel_shift(
        &mut self,
        call: OperationId,
        kind: &str,
        ty: &LlvmType,
        arguments: &[ValueId],
    ) -> Result<Option<ValueId>> {
        let block = self.parent(call);
        let (first, second, count) = (arguments[0], arguments[1], arguments[2]);
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let constant = self
            .splat_lane(count)
            .map(|c| c.rem_euclid(i128::from(width)));
        let features = self.policy.features.clone();
        let rotate_form = if first == second
            && matches!(width, 32 | 64)
            && features.contains(FeatureAVX512)
            && features.contains(FeatureVLX)
        {
            let immediate = constant.is_some();
            Some(match (kind, width, immediate) {
                ("fshl", 32, true) => VPROLDZ128ri,
                ("fshl", 64, true) => VPROLQZ128ri,
                ("fshr", 32, true) => VPRORDZ128ri,
                ("fshr", 64, true) => VPRORQZ128ri,
                ("fshl", 32, false) => VPROLVDZ128rr,
                ("fshl", 64, false) => VPROLVQZ128rr,
                ("fshr", 32, false) => VPRORVDZ128rr,
                _ => VPRORVQZ128rr,
            })
        } else {
            None
        };
        if let Some(opcode) = rotate_form {
            if let Some(amount) = constant {
                return Ok(Some(self.vector_unary(
                    block,
                    opcode,
                    "src1",
                    first,
                    Some(amount),
                )?));
            }
            if let Some(Selected::Value(folded)) =
                self.fold_binary_load(block, opcode, first, count, false, vector_bits(ty)?)?
            {
                return Ok(Some(folded));
            }
            return Ok(Some(self.vector_binary(block, opcode, first, count)?));
        }
        let Some(amount) = constant.filter(|_| matches!(width, 16 | 32 | 64)) else {
            return Ok(None);
        };
        if amount == 0 {
            // A whole lane of one input: the first's for fshl, the second's for fshr.
            return self.select_value_now(if kind == "fshl" { first } else { second });
        }
        let (left, right) = match width {
            16 => (PSLLWri, PSRLWri),
            32 => (PSLLDri, PSRLDri),
            _ => (PSLLQri, PSRLQri),
        };
        let (left_count, right_count) = if kind == "fshl" {
            (amount, i128::from(width) - amount)
        } else {
            (i128::from(width) - amount, amount)
        };
        let low = self.vector_unary(block, right, "src1", second, Some(right_count))?;
        let high = self.vector_unary(block, left, "src1", first, Some(left_count))?;
        Ok(Some(self.vector_binary(block, PORrr, high, low)?))
    }

    fn splat_bytes(&mut self, byte: u8) -> Result<ValueId> {
        self.bits128(u128::from_le_bytes([byte; 16]))
    }

    /// The number of set bits of each byte, as LLVM's LowerVectorCTPOP: two PSHUFB lookups of
    /// the nibbles with SSSE3, else the sums of bit pairs, nibbles and bytes in SSE2.
    fn byte_counts(&mut self, block: crate::ir::BlockId, source: ValueId) -> Result<ValueId> {
        if self.policy.features.contains(FeatureSSSE3) {
            let mask = self.splat_bytes(0x0F)?;
            let mut table_bytes = [0u8; 16];
            for (i, byte) in table_bytes.iter_mut().enumerate() {
                *byte = (i as u32).count_ones() as u8;
            }
            let table = self.bits128(u128::from_le_bytes(table_bytes))?;
            let lo = self.vector_binary(block, PANDrr, source, mask)?;
            let hi = self.vector_unary(block, PSRLWri, "src1", source, Some(4))?;
            let hi = self.vector_binary(block, PANDrr, hi, mask)?;
            let lo = self.vector_binary(block, PSHUFBrr, table, lo)?;
            let hi = self.vector_binary(block, PSHUFBrr, table, hi)?;
            return self.vector_binary(block, PADDBrr, lo, hi);
        }
        // x - ((x >> 1) & 0x55): the count of each pair of bits.
        let pairs = self.vector_unary(block, PSRLWri, "src1", source, Some(1))?;
        let m55 = self.splat_bytes(0x55)?;
        let pairs = self.vector_binary(block, PANDrr, pairs, m55)?;
        let value = self.vector_binary(block, PSUBBrr, source, pairs)?;
        // (x & 0x33) + ((x >> 2) & 0x33): of each nibble.
        let mask = self.splat_bytes(0x33)?;
        let low = self.vector_binary(block, PANDrr, value, mask)?;
        let high = self.vector_unary(block, PSRLWri, "src1", value, Some(2))?;
        let high = self.vector_binary(block, PANDrr, high, mask)?;
        let value = self.vector_binary(block, PADDBrr, low, high)?;
        // (x + (x >> 4)) & 0x0F: of each byte.
        let high = self.vector_unary(block, PSRLWri, "src1", value, Some(4))?;
        let value = self.vector_binary(block, PADDBrr, value, high)?;
        let m0f = self.splat_bytes(0x0F)?;
        self.vector_binary(block, PANDrr, value, m0f)
    }

    /// The sums of the bytes of each `width`-bit lane, as LLVM's LowerHorizontalByteSum.
    fn sum_bytes(
        &mut self,
        block: crate::ir::BlockId,
        counts: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        if width == 8 {
            return Ok(counts);
        }
        if width == 16 {
            let shifted = self.vector_unary(block, PSLLWri, "src1", counts, Some(8))?;
            let sums = self.vector_binary(block, PADDBrr, shifted, counts)?;
            return self.vector_unary(block, PSRLWri, "src1", sums, Some(8));
        }
        let zero = self.bits128(0)?;
        if width == 64 {
            return self.vector_binary(block, PSADBWrr, counts, zero);
        }
        let high = self.vector_binary(block, PUNPCKHDQrr, counts, zero)?;
        let high = self.vector_binary(block, PSADBWrr, high, zero)?;
        let low = self.vector_binary(block, PUNPCKLDQrr, counts, zero)?;
        let low = self.vector_binary(block, PSADBWrr, low, zero)?;
        self.vector_binary(block, PACKUSWBrr, low, high)
    }

    /// The leading zeros of each lane with SSSE3, as LLVM's LowerVectorCTLZInRegLUT.
    fn leading_zeros_lookup(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        let table = self.bits128(u128::from_le_bytes([
            4, 3, 2, 2, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0,
        ]))?;
        let zero = self.bits128(0)?;
        let high = self.vector_unary(block, PSRLWri, "src1", source, Some(4))?;
        let m0f = self.splat_bytes(0x0F)?;
        let high = self.vector_binary(block, PANDrr, high, m0f)?;
        let low = self.vector_binary(block, PSHUFBrr, table, source)?;
        let high_zero = self.vector_binary(block, PCMPEQBrr, high, zero)?;
        let low = self.vector_binary(block, PANDrr, low, high_zero)?;
        let high = self.vector_binary(block, PSHUFBrr, table, high)?;
        let mut result = self.vector_binary(block, PADDBrr, low, high)?;
        let mut half = 8u32;
        while half < width {
            let equal = match half {
                8 => PCMPEQBrr,
                16 => PCMPEQWrr,
                _ => PCMPEQDrr,
            };
            let upper_zero = self.vector_binary(block, equal, source, zero)?;
            let shift = match 2 * half {
                16 => PSRLWri,
                32 => PSRLDri,
                _ => PSRLQri,
            };
            let upper_zero =
                self.vector_unary(block, shift, "src1", upper_zero, Some(i128::from(half)))?;
            let lower = self.vector_binary(block, PANDrr, upper_zero, result)?;
            let upper = self.vector_unary(block, shift, "src1", result, Some(i128::from(half)))?;
            let add = match 2 * half {
                16 => PADDWrr,
                32 => PADDDrr,
                _ => PADDQrr,
            };
            result = self.vector_binary(block, add, upper, lower)?;
            half *= 2;
        }
        Ok(result)
    }

    fn shift_lanes_right(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        width: u32,
        amount: u32,
    ) -> Result<ValueId> {
        if width > 8 {
            let opcode = match width {
                16 => PSRLWri,
                32 => PSRLDri,
                _ => PSRLQri,
            };
            return self.vector_unary(block, opcode, "src1", value, Some(i128::from(amount)));
        }
        // No byte shift: shift words and clear what came from the byte above.
        let shifted = self.vector_unary(block, PSRLWri, "src1", value, Some(i128::from(amount)))?;
        let mask = self.splat_bytes(0xFFu8 >> amount)?;
        self.vector_binary(block, PANDrr, shifted, mask)
    }

    /// `ctpop`, `ctlz` or `cttz` of each `width`-bit lane of `source`.
    pub(super) fn vector_bit_count(
        &mut self,
        block: crate::ir::BlockId,
        kind: &str,
        source: ValueId,
        width: u32,
    ) -> Result<ValueId> {
        let mut source = source;
        if kind == "ctlz" {
            if self.policy.features.contains(FeatureSSSE3) {
                return self.leading_zeros_lookup(block, source, width);
            }
            let mut amount = 1;
            while amount < width {
                let shifted = self.shift_lanes_right(block, source, width, amount)?;
                source = self.vector_binary(block, PORrr, source, shifted)?;
                amount *= 2;
            }
            let ones = self.bits128(u128::MAX)?;
            source = self.vector_binary(block, PXORrr, source, ones)?;
        } else if kind == "cttz" {
            let ones = self.bits128(u128::MAX)?;
            let add = match width {
                8 => PADDBrr,
                16 => PADDWrr,
                32 => PADDDrr,
                _ => PADDQrr,
            };
            let less = self.vector_binary(block, add, source, ones)?;
            source = self.vector_binary(block, PANDNrr, source, less)?;
        }
        let counts = self.byte_counts(block, source)?;
        self.sum_bytes(block, counts, width)
    }

    /// Whether a dword product of `a` and `b` is one `pmaddwd`, as LLVM's `combineMulToPMADDWD()`
    /// decides: both factors are signed words, and the high word and its next bit of one of them
    /// are zero, so that its high word's product adds nothing and its low word is the factor
    /// itself. Not on CPUs where `pmaddwd` is slow, nor in ZMM registers without BWI.
    pub(super) fn word_factors(&self, a: ValueId, b: ValueId) -> bool {
        let features = &self.policy.features;
        if features.contains(TuningSlowPMADDWD) || (self.zmm && !features.contains(FeatureBWI)) {
            return false;
        }
        let sign_bits = |value| {
            crate::isel::generic_analysis::known_bits::value_num_sign_bits(
                self.cx,
                Some(self.source),
                value,
                0,
            )
        };
        if sign_bits(a) <= 16 || sign_bits(b) <= 16 {
            return false;
        }
        [a, b].into_iter().any(|factor| {
            crate::isel::generic_analysis::known_bits::value_known_bits(
                self.cx,
                Some(self.source),
                factor,
                0,
            )
            .is_some_and(|known| known.count_max_active_bits() <= 15)
        })
    }

    /// A dword `add` of a `pmaddwd` product (`word_factors()`) that only it reads, in its block,
    /// and another term: one `vpdpwssd` of AVX-512 VNNI (with VL for XMM and YMM) or AVX-VNNI,
    /// which adds the product to the term in its tied destination, as LLVM's patterns of
    /// `X86vpmaddwd_su` take it. Only on CPUs tuned `fast-dpwssd`: on others LLVM's machine
    /// combiner splits it again where the latency of its tied accumulator lengthens a chain, which
    /// selection cannot see.
    pub(super) fn word_product_sum(&mut self, value: OperationId) -> Result<Option<ValueId>> {
        let features = &self.policy.features;
        if !features.contains(TuningFastDPWSSD) {
            return Ok(None);
        }
        let opcode =
            if features.contains(FeatureVNNI) && (self.zmm || features.contains(FeatureVLX)) {
                VPDPWSSDZ128rr
            } else if features.contains(FeatureAVXVNNI) && !self.zmm {
                VPDPWSSDrr
            } else {
                return Ok(None);
            };
        let terms = matchers::data_inputs(self.cx, value);
        for (product, other) in [(terms[0], terms[1]), (terms[1], terms[0])] {
            let Some(multiply) = matchers::defining_op(self.cx, product) else {
                continue;
            };
            if self.cx.opcode(multiply) != GenericOp::Mul.id()
                || self.cx.value(product).uses().len() != 1
                || self.cx.operation(multiply).block != self.cx.operation(value).block
            {
                continue;
            }
            let factors = matchers::data_inputs(self.cx, multiply);
            let (a, b) = (factors[0], factors[1]);
            if !self.word_factors(a, b) {
                continue;
            }
            let opcode = self.form(opcode)?;
            let block = self.parent(value);
            let (other, a, b) = (
                self.vector_input(other),
                self.vector_input(a),
                self.vector_input(b),
            );
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", other)
                    .reg("src2", a)
                    .reg("src3", b),
            )?;
            return Ok(Some(built.result("dst")));
        }
        Ok(None)
    }

    /// The signed dword in every lane of a constant factor that is not undefined, which a widened
    /// short vector has; none if they differ.
    fn splat_factor(&self, value: ValueId) -> Option<i128> {
        if !matchers::matches(self.cx, value, &[GenericOp::Constant])
            || matchers::is_zeroinitializer(self.cx, value)
        {
            return None;
        }
        let lanes = matchers::int_lanes(self.cx, value)?;
        let mut values = lanes.iter().filter_map(|lane| match lane {
            matchers::IntLane::Value(bits) => Some(i128::from(*bits as u32 as i32)),
            _ => None,
        });
        let first = values.next()?;
        values.all(|other| other == first).then_some(first)
    }

    /// The dword product `x * factor` for a factor `2^a +- 1` or its negation as a shift and an add
    /// or subtract: two cycles where `pmulld` takes three on Zen 5 and ten on Intel's cores. `2^a
    /// +- 2^b` takes a second shift, worth it on CPUs tuned for slow `pmulld` or with two vector
    /// shifts per cycle (`TuningFastImmVectorShift`), and in place of the sequence SSE2 needs. Both
    /// are where LLVM does it; it negates `x * 3` for a factor of -3, though, and here that is
    /// `x - (x << 2)`.
    fn multiply_by_shifts(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        factor: i128,
    ) -> Result<Option<ValueId>> {
        let shifts = if factor < 0 {
            // x * -(2^a - 2^b) is the same difference the other way around.
            let low = -factor & factor;
            let high = low - factor;
            (high & (high - 1) == 0).then(|| (high.trailing_zeros(), low.trailing_zeros(), false))
        } else if factor > 0 {
            two_shifts(factor)
        } else {
            None
        };
        let Some((a, b, plus)) = shifts else {
            return Ok(None);
        };
        let features = &self.policy.features;
        if a >= 32
            || b > 0
                && features.contains(FeatureSSE41)
                && !features.contains(TuningSlowPMULLD)
                && !features.contains(TuningFastImmVectorShift)
        {
            return Ok(None);
        }
        let high = self.shift_left_dwords(block, x, a)?;
        let low = self.shift_left_dwords(block, x, b)?;
        let (opcode, first, second) = match (plus, factor < 0) {
            (true, _) => (PADDDrr, high, low),
            (false, true) => (PSUBDrr, low, high),
            (false, false) => (PSUBDrr, high, low),
        };
        Ok(Some(self.vector_binary(block, opcode, first, second)?))
    }

    fn shift_left_dwords(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        count: u32,
    ) -> Result<ValueId> {
        match count {
            0 => Ok(x),
            // An add runs on more ports than a shift.
            1 => self.vector_binary(block, PADDDrr, x, x),
            _ => self.vector_unary(block, PSLLDri, "src1", x, Some(i128::from(count))),
        }
    }

    /// `mul` of byte, dword and qword lanes (words are plain `pmullw`).
    pub(super) fn vector_multiply(&mut self, instruction: OperationId) -> Result<Selected> {
        let block = self.parent(instruction);
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (mut a, mut b) = (inputs[0], inputs[1]);
        let result = matchers::result_value(self.cx, instruction);
        let ty = matchers::value_type(self.cx, result);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let features = self.policy.features.clone();
        if width == 8 {
            return Ok(Selected::Value(self.byte_multiply(block, a, b)?));
        }
        if width == 32 {
            if self.word_factors(a, b) {
                if let Some(folded) =
                    self.fold_binary_load(block, PMADDWDrr, a, b, true, vector_bits(&ty)?)?
                {
                    return Ok(folded);
                }
                return Ok(Selected::Value(self.vector_binary(block, PMADDWDrr, a, b)?));
            }
            for (x, constant) in [(a, b), (b, a)] {
                if let Some(factor) = self.splat_factor(constant)
                    && let Some(product) = self.multiply_by_shifts(block, x, factor)?
                {
                    return Ok(Selected::Value(product));
                }
            }
            if features.contains(FeatureSSE41)
                && let Some(folded) =
                    self.fold_binary_load(block, PMULLDrr, a, b, true, vector_bits(&ty)?)?
            {
                return Ok(folded);
            }
            return Ok(Selected::Value(self.multiply_dwords(block, a, b)?));
        }
        let mut factor = self.splat_lane(a);
        if factor.is_some() {
            std::mem::swap(&mut a, &mut b);
        } else {
            factor = self.splat_lane(b);
        }
        if let Some(f) = factor {
            let f = (f as u128) & u128::from(u64::MAX);
            if f != 0 && f & (f - 1) == 0 {
                // A GEP's stride: a shift.
                return Ok(Selected::Value(self.vector_unary(
                    block,
                    PSLLQri,
                    "src1",
                    a,
                    Some(i128::from(f.ilog2())),
                )?));
            }
        }
        let narrowed = if features.contains(FeatureSSE41)
            && self.vector_sign_bits(a, 0) > 32
            && self.vector_sign_bits(b, 0) > 32
        {
            Some(PMULDQrr)
        } else if self.vector_zero_bits(a, 0) >= 32 && self.vector_zero_bits(b, 0) >= 32 {
            Some(PMULUDQrr)
        } else {
            None
        };
        if let Some(opcode) = narrowed {
            return Ok(Selected::Value(self.vector_binary(block, opcode, a, b)?));
        }
        if features.contains(FeatureDQI)
            && (self.zmm || features.contains(FeatureVLX))
            && features.contains(FeatureAVX512)
        {
            if let Some(folded) =
                self.fold_binary_load(block, VPMULLQZ128rr, a, b, true, vector_bits(&ty)?)?
            {
                return Ok(folded);
            }
            return Ok(Selected::Value(self.vector_binary(
                block,
                VPMULLQZ128rr,
                a,
                b,
            )?));
        }
        let small = factor
            .map(|f| (f as u128) & u128::from(u64::MAX))
            .filter(|&f| 0 < f && f < 1 << 32);
        if small.is_some() {
            // No high half: the low product and one cross product.
            let even = self.vector_binary(block, PMULUDQrr, a, b)?;
            let high_a = self.vector_unary(block, PSRLQri, "src1", a, Some(32))?;
            let cross = self.vector_binary(block, PMULUDQrr, high_a, b)?;
            let cross = self.vector_unary(block, PSLLQri, "src1", cross, Some(32))?;
            return Ok(Selected::Value(
                self.vector_binary(block, PADDQrr, even, cross)?,
            ));
        }
        // (a0 + a1*2^32)(b0 + b1*2^32) modulo 2^64 needs the low product plus both cross
        // products; the high-high term disappears.
        let even = self.vector_binary(block, PMULUDQrr, a, b)?;
        let high_a = self.vector_unary(block, PSRLQri, "src1", a, Some(32))?;
        let high_b = self.vector_unary(block, PSRLQri, "src1", b, Some(32))?;
        let ab = self.vector_binary(block, PMULUDQrr, a, high_b)?;
        let ba = self.vector_binary(block, PMULUDQrr, high_a, b)?;
        let cross = self.vector_binary(block, PADDQrr, ab, ba)?;
        let cross = self.vector_unary(block, PSLLQri, "src1", cross, Some(32))?;
        Ok(Selected::Value(
            self.vector_binary(block, PADDQrr, even, cross)?,
        ))
    }
}

/// A packed multiply implementing independent constant word shifts (Python's
/// `word_shift_multiply`).
pub fn word_shift_multiply(
    op: GenericOp,
    features: &crate::x86::features::Features,
) -> Option<Opcode> {
    if !features.contains(FeatureAVX2) {
        return None;
    }
    match op {
        GenericOp::Shl => Some(PMULLWrr),
        GenericOp::Lshr => Some(PMULHUWrr),
        _ => None,
    }
}
