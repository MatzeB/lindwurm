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
use crate::x86::features::{FeatureAVX, FeatureSSE41};
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};

const PACKED_MEMORY_FORMS: &[(&str, &str)] = &[
    ("ADDPDrr", "ADDPDrm"),
    ("ADDPSrr", "ADDPSrm"),
    ("ANDNPSrr", "ANDNPSrm"),
    ("ANDPSrr", "ANDPSrm"),
    ("DIVPDrr", "DIVPDrm"),
    ("DIVPSrr", "DIVPSrm"),
    ("MULPDrr", "MULPDrm"),
    ("MULPSrr", "MULPSrm"),
    ("ORPSrr", "ORPSrm"),
    ("PADDBrr", "PADDBrm"),
    ("PADDDrr", "PADDDrm"),
    ("PADDQrr", "PADDQrm"),
    ("PADDSBrr", "PADDSBrm"),
    ("PADDSWrr", "PADDSWrm"),
    ("PADDUSBrr", "PADDUSBrm"),
    ("PADDUSWrr", "PADDUSWrm"),
    ("PADDWrr", "PADDWrm"),
    ("PCMPEQBrr", "PCMPEQBrm"),
    ("PCMPEQDrr", "PCMPEQDrm"),
    ("PCMPEQQrr", "PCMPEQQrm"),
    ("PCMPEQWrr", "PCMPEQWrm"),
    ("PCMPGTBrr", "PCMPGTBrm"),
    ("PCMPGTDrr", "PCMPGTDrm"),
    ("PCMPGTQrr", "PCMPGTQrm"),
    ("PCMPGTWrr", "PCMPGTWrm"),
    ("PMADDWDrr", "PMADDWDrm"),
    ("PMULDQrr", "PMULDQrm"),
    ("PMULHUWrr", "PMULHUWrm"),
    ("PMULHWrr", "PMULHWrm"),
    ("PMULLDrr", "PMULLDrm"),
    ("PMULLWrr", "PMULLWrm"),
    ("PMULUDQrr", "PMULUDQrm"),
    ("PSHUFBrr", "PSHUFBrm"),
    ("PSUBBrr", "PSUBBrm"),
    ("PSUBDrr", "PSUBDrm"),
    ("PSUBQrr", "PSUBQrm"),
    ("PSUBSBrr", "PSUBSBrm"),
    ("PSUBSWrr", "PSUBSWrm"),
    ("PSUBUSBrr", "PSUBUSBrm"),
    ("PSUBUSWrr", "PSUBUSWrm"),
    ("PSUBWrr", "PSUBWrm"),
    ("SUBPDrr", "SUBPDrm"),
    ("SUBPSrr", "SUBPSrm"),
    ("VPMULLQZ128rr", "VPMULLQZ128rm"),
    ("VPROLVDZ128rr", "VPROLVDZ128rm"),
    ("VPROLVQZ128rr", "VPROLVQZ128rm"),
    ("VPRORVDZ128rr", "VPRORVDZ128rm"),
    ("VPRORVQZ128rr", "VPRORVQZ128rm"),
    ("VPSLLVDrr", "VPSLLVDrm"),
    ("VPSLLVQrr", "VPSLLVQrm"),
    ("VPSRAVDrr", "VPSRAVDrm"),
    ("VPSRLVDrr", "VPSRLVDrm"),
    ("VPSRLVQrr", "VPSRLVQrm"),
    ("XORPSrr", "XORPSrm"),
];


/// 256-bit forms whose names do not follow from the 128-bit ones.
const YMM_FORMS: &[(&str, &str)] = &[
    ("PBLENDVBrr0", "VPBLENDVBYrrr"),
    ("VPBLENDVBrrr", "VPBLENDVBYrrr"),
    ("V_SET0", "AVX_SET0"),
    ("V_SETALLONES", "AVX2_SETALLONES"),
    ("VPABSQZ128rr", "VPABSQZ256rr"),
    ("VPSRAQZ128ri", "VPSRAQZ256ri"),
    ("VPSRAQZ128rr", "VPSRAQZ256rr"),
    ("VPSRAVQZ128rr", "VPSRAVQZ256rr"),
    ("VPSLLVWZ128rr", "VPSLLVWZ256rr"),
    ("VPSRLVWZ128rr", "VPSRLVWZ256rr"),
    ("VPSRAVWZ128rr", "VPSRAVWZ256rr"),
    ("VPMULLQZ128rr", "VPMULLQZ256rr"),
    ("VPMULLQZ128rm", "VPMULLQZ256rm"),
    ("VPROLDZ128ri", "VPROLDZ256ri"),
    ("VPROLQZ128ri", "VPROLQZ256ri"),
    ("VPRORDZ128ri", "VPRORDZ256ri"),
    ("VPRORQZ128ri", "VPRORQZ256ri"),
    ("VPROLVDZ128rr", "VPROLVDZ256rr"),
    ("VPROLVQZ128rr", "VPROLVQZ256rr"),
    ("VPRORVDZ128rr", "VPRORVDZ256rr"),
    ("VPRORVQZ128rr", "VPRORVQZ256rr"),
    ("VPROLVDZ128rm", "VPROLVDZ256rm"),
    ("VPROLVQZ128rm", "VPROLVQZ256rm"),
    ("VPRORVDZ128rm", "VPRORVDZ256rm"),
    ("VPRORVQZ128rm", "VPRORVQZ256rm"),
];

/// The AVX/AVX2 256-bit form of a 128-bit vector instruction: VEX `V` in front, `Y` before the
/// operand kinds.
pub fn ymm_form(opcode: Opcode) -> Result<Opcode> {
    if let Some((_, wide)) = YMM_FORMS.iter().find(|(from, _)| *from == opcode.name()) {
        return Opcode::by_name(wide).ok_or_else(|| format!("No 256-bit form of {}", opcode.name()));
    }
    let name = opcode.name();
    let stem = name.trim_end_matches(['r', 'm', 'i']);
    let form = &name[stem.len()..];
    let stem = if stem.starts_with('V') { stem.to_string() } else { format!("V{stem}") };
    let wide = format!("{stem}Y{form}");
    Opcode::by_name(&wide).ok_or_else(|| format!("No 256-bit form of {name}"))
}

/// The lane count and element of a fixed vector type.
pub fn vector_shape(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector { count, scalable: false, element } => Some((*count, element)),
        _ => None,
    }
}

/// The bits of a lane: 32 and 64 for float and double, the width of 8/16/32/64-bit integers,
/// 64 for pointers.
pub fn element_bits(element: &LlvmType) -> Result<u32> {
    match element {
        LlvmType::Float => Ok(32),
        LlvmType::Double => Ok(64),
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Ok(*bits),
        LlvmType::Pointer { address_space: 0 } => Ok(64),
        other => Err(format!("Unsupported X86 vector element type: {other:?}")),
    }
}

/// The bits of a vector value: 32, 64, 128 or 256.
pub fn vector_bits(ty: &LlvmType) -> Result<u32> {
    let (count, element) = vector_shape(ty).ok_or("not a vector")?;
    let bits = element_bits(element)? * count as u32;
    if !matches!(bits, 32 | 64 | 128 | 256) {
        return Err(format!("X86 vector requires legalization: {bits} bits"));
    }
    Ok(bits)
}

impl Selector<'_> {
    /// Whether `operation` works on 256-bit vectors, which only graphs vector legalization gave
    /// YMM pieces have.
    pub fn is_ymm_operation(&self, operation: OperationId) -> bool {
        let operands = self.cx.operation(operation).operands();
        let mut values: Vec<ValueId> = self.cx.operation(operation).results().to_vec();
        let shuffle = GenericOp::from_id(self.cx.opcode(operation)) == Some(GenericOp::ShuffleVector);
        // The lane indices of a shuffle are no vector data.
        let count = if shuffle { operands.len().min(2) } else { operands.len() };
        values.extend(operands[..count].iter().filter_map(|&o| self.cx.operand(o).value));
        values.into_iter().any(|value| {
            if self.cx.value(value).ty == Type::State {
                return false;
            }
            let ty = matchers::value_type(self.cx, value);
            match vector_shape(&ty) {
                Some((count, element)) => {
                    *element != LlvmType::Integer(1)
                        && element_bits(element).is_ok_and(|bits| u64::from(bits) * count == 256)
                }
                None => false,
            }
        })
    }

    /// `opcode`, or its 256-bit form while selecting 256-bit vectors.
    pub fn form(&self, opcode: Opcode) -> Result<Opcode> {
        if self.ymm { ymm_form(opcode) } else { Ok(opcode) }
    }

    fn vector_input(&self, value: ValueId) -> Input {
        if self.is_selected(value) { Input::Now(value) } else { Input::Later(value) }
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
        let built = self.build(MachineBuilder::new(opcode, block).reg("src1", first).reg("src2", second))?;
        Ok(built.result("dst"))
    }

    // Constants.

    /// 128 bits, in both halves of a YMM register when selecting 256-bit vectors.
    pub fn bits128(&mut self, bits: u128) -> Result<ValueId> {
        if self.ymm { self.constant_bits(bits, bits, 256) } else { self.constant_bits(bits, 0, 128) }
    }

    /// Lanes of `width` bits of a whole vector register, 128 or 256 bits as `ymm` says.
    fn lane_constant(&mut self, lanes: &[u128], width: u32) -> Result<ValueId> {
        let mut words = [0u128; 2];
        for (lane, value) in lanes.iter().enumerate() {
            let mask = if width == 128 { u128::MAX } else { (1u128 << width) - 1 };
            let at = lane as u32 * width;
            words[(at / 128) as usize] |= (value & mask) << (at % 128);
        }
        self.constant_bits(words[0], words[1], if self.ymm { 256 } else { 128 })
    }

    fn all_ones(&mut self) -> Result<ValueId> {
        self.bits128(u128::MAX)
    }

    fn vector_not(&mut self, block: crate::ir::BlockId, value: ValueId) -> Result<ValueId> {
        let ones = self.all_ones()?;
        self.vector_binary(block, XORPSrr, value, ones)
    }

    fn vector_binary_imm(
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
            MachineBuilder::new(opcode, block).reg("src1", first).reg("src2", second).imm("src3", immediate),
        )?;
        Ok(built.result("dst"))
    }

    /// `value` in every `lane`-bit lane of a 128-bit register.
    fn splat(&mut self, value: i128, lane: u32) -> Result<ValueId> {
        let mask = if lane == 128 { u128::MAX } else { (1u128 << lane) - 1 };
        let bits = (0..128 / lane).fold(0u128, |bits, i| bits | ((value as u128 & mask) << (lane * i)));
        self.bits128(bits)
    }

    /// A vector instruction of one register operand (named `name`) and perhaps an immediate.
    fn vector_unary(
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
    fn flip_sign(&mut self, block: crate::ir::BlockId, value: ValueId, width: u32, lanes: u64) -> Result<ValueId> {
        let sign = 1u128 << (width - 1);
        if matchers::matches(self.cx, value, &[GenericOp::Constant]) && !matchers::is_zeroinitializer(self.cx, value) {
            if let Some(found) = matchers::int_lanes(self.cx, value) {
                if found.iter().all(|l| matches!(l, matchers::IntLane::Value(_))) {
                    let flipped: Vec<u128> = found
                        .iter()
                        .map(|l| match l {
                            matchers::IntLane::Value(v) => v ^ sign,
                            _ => 0,
                        })
                        .collect();
                    return self.lane_constant(&flipped, width);
                }
            }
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
                let combine = if predicate == Predicate::Ueq { ORPSrr } else { ANDPSrr };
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
        let built = self.build(MachineBuilder::new(opcode, block).reg("src1", a).reg("src2", b).imm("cc", code))?;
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
        if GenericOp::from_id(self.cx.opcode(compare)) == Some(GenericOp::Fcmp) {
            return self.float_compare(block, predicate, a, b, width);
        }
        let index = [8, 16, 32, 64].iter().position(|&w| w == width).ok_or("lane width")?;
        let equal = [PCMPEQBrr, PCMPEQWrr, PCMPEQDrr, PCMPEQQrr][index];
        let greater = [PCMPGTBrr, PCMPGTWrr, PCMPGTDrr, PCMPGTQrr][index];
        if matches!(predicate, Predicate::Eq | Predicate::Ne) {
            let mask = match self.fold_binary_load(block, equal, a, b, true, bits)? {
                Some(Selected::Value(mask)) => mask,
                _ => self.vector_binary(block, equal, a, b)?,
            };
            return if predicate == Predicate::Eq { Ok(mask) } else { self.vector_not(block, mask) };
        }
        if matches!(predicate, Predicate::Ugt | Predicate::Uge | Predicate::Ult | Predicate::Ule) {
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
        if negate { self.vector_not(block, mask) } else { Ok(mask) }
    }

    /// The constant lane index of an `extract_element` or `insert_element`, none when it is out
    /// of range.
    fn lane_index(&self, operation: OperationId) -> Result<Option<u64>> {
        let operands = self.cx.operation(operation).operands();
        let index = matchers::operand_value(self.cx, *operands.last().ok_or("no lane index")?);
        let constant = matchers::int_constant(self.cx, index).ok_or("X86 vector lane indices must be constant")?;
        let bits = matchers::integer_bits(self.cx, index);
        let wrapped = num_integer::Integer::mod_floor(constant, &(num_bigint::BigInt::from(1) << bits));
        let vector = matchers::data_inputs(self.cx, operation)[0];
        let (count, _) = vector_shape(&matchers::value_type(self.cx, vector)).ok_or("not a vector")?;
        let number = num_traits::ToPrimitive::to_u64(&wrapped).ok_or("a lane index")?;
        Ok((number < count).then_some(number))
    }

    /// A 128-bit half of a 256-bit value.
    fn extract_half(&mut self, block: crate::ir::BlockId, value: ValueId, upper: bool) -> Result<ValueId> {
        self.vector_unary(block, VEXTRACTI128rri, "src1", value, Some(i128::from(upper)))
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
            lanes[1..].iter().all(|l| !matches!(l, matchers::IntLane::Value(v) if *v != 0))
        })
    }

    /// A store of qword lane 1 of a 128-bit half that only the store reads, as `movhps` of that
    /// half (`vextracti128 $1` first for the upper half of a YMM register): no shift down before
    /// a `movsd`. None for other stores.
    pub(super) fn select_lane_store(
        &mut self,
        store: OperationId,
        value: ValueId,
        pointer: ValueId,
    ) -> Result<Option<Selected>> {
        if self.cx.value(value).uses().len() != 1 || !matchers::matches(self.cx, value, &[GenericOp::ExtractElement]) {
            return Ok(None);
        }
        let extract = matchers::defining_op(self.cx, value).ok_or("an extract without its operation")?;
        let source = matchers::data_inputs(self.cx, extract)[0];
        let ty = matchers::value_type(self.cx, source);
        let index = self.lane_index(extract)?;
        let Some((_, element)) = vector_shape(&ty) else { return Ok(None) };
        let Ok(width) = element_bits(element) else { return Ok(None) };
        let bits = vector_bits(&ty).unwrap_or(0);
        let Some(index) = index.filter(|i| i % 2 == 1) else { return Ok(None) };
        if width != 64 || !matches!(bits, 128 | 256) {
            return Ok(None);
        }
        let block = self.parent(store);
        let half = if bits == 256 { self.extract_half(block, source, index >= 2)? } else { source };
        let address = self.match_address(pointer, 64, false, true)?;
        let state = self.state_input(store);
        let input = self.vector_input(half);
        let builder = MachineBuilder::new(MOVHPSmr, block).state(Input::Later(state)).reg("src", input);
        let builder = self.with_address(builder, "dst", &address, false)?;
        let built = self.build(builder)?;
        Ok(Some(Selected::Value(built.state().expect("a store's state"))))
    }

    fn vector_extract(&mut self, instruction: OperationId) -> Result<Selected> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let ty = matchers::value_type(self.cx, source);
        let (count, _) = vector_shape(&ty).ok_or("not a vector")?;
        let index = self.lane_index(instruction)?;
        let block = self.parent(instruction);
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

    fn extract_lane(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        ty: &LlvmType,
        _lanes: u64,
        index: Option<u64>,
    ) -> Result<Selected> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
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
                let built = self.build(MachineBuilder::new(opcode, block).reg("src1", input).imm("src2", i128::from(index)))?;
                return Ok(Selected::Value(built.result("dst")));
            }
        }
        let value = match index {
            None => self.bits128(0)?,
            Some(index) => self.shift_bytes(block, source, index as u32 * width / 8, false)?,
        };
        if floating {
            return Ok(self.selected_or_forward(value));
        }
        let opcode = if width == 64 { MOVPQIto64rr } else { MOVPDI2DIrr };
        let input = self.vector_input(value);
        Ok(Selected::Value(self.build(MachineBuilder::new(opcode, block).reg("src", input))?.result("dst")))
    }

    /// The whole register shifted by `count` bytes.
    fn shift_bytes(&mut self, block: crate::ir::BlockId, value: ValueId, count: u32, left: bool) -> Result<ValueId> {
        if count == 0 {
            return Ok(value);
        }
        self.vector_unary(block, if left { PSLLDQri } else { PSRLDQri }, "src1", value, Some(i128::from(count)))
    }

    fn register_move(&mut self, block: crate::ir::BlockId, opcode: Opcode, value: ValueId) -> Result<ValueId> {
        let input = self.vector_input(value);
        Ok(self.build(MachineBuilder::new(opcode, block).reg("src", input))?.result("dst"))
    }

    fn vector_insert(&mut self, instruction: OperationId) -> Result<Selected> {
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (source, scalar) = (inputs[0], inputs[1]);
        let result = matchers::result_value(self.cx, instruction);
        let ty = matchers::value_type(self.cx, result);
        let index = self.lane_index(instruction)?;
        let block = self.parent(instruction);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        if vector_bits(&ty)? == 256 {
            return match index {
                None => Ok(Selected::Value(self.constant_bits(0, 0, 256)?)),
                Some(_) => Err("inserts into 256-bit vectors are not selected yet".into()),
            };
        }
        let Some(index) = index else { return Ok(Selected::Value(self.bits128(0)?)) };
        if *element == LlvmType::Integer(8) && !self.policy.features.contains(FeatureSSE41) {
            let chained = matchers::defining_op(self.cx, source)
                .is_some_and(|d| GenericOp::from_id(self.cx.opcode(d)) == Some(GenericOp::InsertElement));
            if chained {
                return Err("byte inserts in pairs are not selected yet".into());
            }
        }
        self.insert_lane(block, source, scalar, &ty, index).map(|v| self.selected_or_forward(v))
    }

    fn insert_lane(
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
        if index == 0 && integer && (width >= 32 || !(width == 16 || sse41)) && self.zero_other_lanes(source) {
            // MOVD/MOVQ clear the remaining lanes without retaining a zero vector. A narrow byte
            // needs clearing first where PINSRB is unavailable.
            let value = if width < 32 { self.extended(block, scalar, width, 32, false)? } else { scalar };
            let opcode = if width == 64 { MOV64toPQIrr } else { MOVDI2PDIrr };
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
                MachineBuilder::new(opcode, block).reg("src1", a).reg("src2", b).imm("src3", i128::from(index)),
            )?;
            return Ok(built.result("dst"));
        }
        if !undefined && *element == LlvmType::Float && sse41 {
            // insertps: lane 0 of the scalar's register into lane `index`.
            let (a, b) = (self.vector_input(source), self.vector_input(scalar));
            let built = self.build(
                MachineBuilder::new(INSERTPSrri, block).reg("src1", a).reg("src2", b).imm("src3", i128::from(index << 4)),
            )?;
            return Ok(built.result("dst"));
        }
        let mut value = scalar;
        if integer {
            let opcode = if width == 64 { MOV64toPQIrr } else { MOVDI2PDIrr };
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
            let (first, second) = if index == 0 { (value, source) } else { (source, value) };
            return self.vector_binary_imm(block, SHUFPDrri, first, second, if index == 0 { 2 } else { 0 });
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
            if width == 32 { MOVDI2PDIrm } else { MOV64toPQIrm }
        } else {
            return Ok(None);
        };
        let Some((load, address)) = self.match_load_address_operand(scalar, &Fold::default())? else {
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
        let builder = self.with_address(builder, if undefined { "src" } else { "src2" }, &address, false)?;
        let built = self.build(builder)?;
        self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
        let result = built.result("dst");
        if !undefined || index == 0 {
            return Ok(Some(result));
        }
        if width == 64 {
            return Ok(Some(self.vector_binary_imm(block, SHUFPDrri, result, result, 0)?));
        }
        Ok(Some(self.shift_bytes(block, result, index as u32 * width / 8, true)?))
    }

    /// A shift of byte lanes, which SSE2 lacks, as LLVM does it: a shift of words with the bits
    /// that crossed into a byte masked off; an arithmetic one shifts logically and moves the sign
    /// down with `(x ^ m) - m`, m the shifted sign bit.
    fn byte_shift(&mut self, block: crate::ir::BlockId, op: GenericOp, source: ValueId, count: u32) -> Result<ValueId> {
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
            let shifted = self.vector_unary(block, PSLLWri, "src1", source, Some(i128::from(count)))?;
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
    fn multiply_dwords(&mut self, block: crate::ir::BlockId, a: ValueId, b: ValueId) -> Result<ValueId> {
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
        if lane == 16 {
            (PADDWrr, PSUBWrr, PSRLWri, PSRAWri, PSLLWri)
        } else {
            (PADDDrr, PSUBDrr, PSRLDri, PSRADri, PSLLDri)
        }
    }

    fn shift_lanes(&mut self, block: crate::ir::BlockId, op: Opcode, value: ValueId, count: u32) -> Result<ValueId> {
        if count == 0 { Ok(value) } else { self.vector_unary(block, op, "src1", value, Some(i128::from(count))) }
    }

    /// The high halves of `x * magic` in dword lanes: `pmuludq` (`pmuldq`) of the even lanes and
    /// of the odd ones moved down, the high dwords of the products put back together. Without
    /// SSE4.1 a signed high half is the unsigned one corrected for negative factors.
    fn multiply_high_dwords(&mut self, block: crate::ir::BlockId, x: ValueId, magic: i128, signed: bool) -> Result<ValueId> {
        let sse41 = self.policy.features.contains(FeatureSSE41);
        let factor = self.splat(magic, 32)?;
        let opcode = if signed && sse41 { PMULDQrr } else { PMULUDQrr };
        let even = self.vector_binary(block, opcode, x, factor)?;
        let shuffled = self.vector_unary(block, PSHUFDri, "src1", x, Some(0xF5))?;
        let odd = self.vector_binary(block, opcode, shuffled, factor)?;
        let high;
        if sse41 {
            let even = self.vector_unary(block, PSRLQri, "src1", even, Some(32))?;
            high = self.vector_binary_imm(block, PBLENDWrri, even, odd, 0xCC)?;
        } else {
            let even = self.vector_unary(block, PSHUFDri, "src1", even, Some(0xDD))?;
            let odd = self.vector_unary(block, PSHUFDri, "src1", odd, Some(0xDD))?;
            high = self.vector_binary(block, PUNPCKLDQrr, even, odd)?;
        }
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

    /// The high `width` bits of `x * magic` in each lane. Bytes are widened to words, whose low
    /// product holds the whole one.
    fn multiply_high(&mut self, block: crate::ir::BlockId, x: ValueId, magic: i128, width: u32, signed: bool) -> Result<ValueId> {
        if width == 32 {
            return self.multiply_high_dwords(block, x, magic, signed);
        }
        let factor = self.splat(magic, 16)?;
        if width == 16 {
            return self.vector_binary(block, if signed { PMULHWrr } else { PMULHUWrr }, x, factor);
        }
        let product = self.vector_binary(block, PMULLWrr, x, factor)?;
        self.vector_unary(block, if signed { PSRAWri } else { PSRLWri }, "src1", product, Some(8))
    }

    /// `x * factor` in `lane`-bit lanes, `factor > 1`. Dwords multiply by `2^a +- 2^b` with two
    /// shifts and an add or subtract, as LLVM does; words by `pmullw`.
    fn multiply_low(&mut self, block: crate::ir::BlockId, x: ValueId, factor: i128, lane: u32) -> Result<ValueId> {
        let (add, sub, _, _, shl) = Self::lane_ops(lane);
        if lane == 32 {
            let low = factor & -factor;
            let b = low.trailing_zeros();
            for (high, plus) in [(factor - low, true), (factor + low, false)] {
                if high > 0 && high & (high - 1) == 0 {
                    let a = high.trailing_zeros();
                    let high = self.shift_lanes(block, shl, x, a)?;
                    let low = if b > 0 { self.shift_lanes(block, shl, x, b)? } else { x };
                    return self.vector_binary(block, if plus { add } else { sub }, high, low);
                }
            }
        }
        let value = self.splat(factor, lane)?;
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

    /// Division and remainder of byte, word and dword lanes by one nonzero constant in every
    /// lane (the legalizer scalarizes others): multiply-high sequences as LLVM's, bytes widened
    /// to words for them and packed back. The caller forwards the state chain.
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
        if !matches!(width, 8 | 16 | 32) || values.len() != 1 || values[0] == 0 {
            return Err("X86 vector division requires one nonzero constant divisor of i8/i16/i32 lanes".into());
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
                return Err("division by one is not selected yet".into());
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
        let (target_type, source_type) = (matchers::value_type(self.cx, result), matchers::value_type(self.cx, source));
        let (Some((target_count, target_element)), Some((source_count, source_element))) =
            (vector_shape(&target_type), vector_shape(&source_type))
        else {
            return Err("Unsupported X86 vector integer cast".into());
        };
        if *source_element == LlvmType::Integer(1) {
            // A compare's mask, at the width of the compare's operands.
            let compare = matchers::defining_op(self.cx, source)
                .filter(|&c| matches!(GenericOp::from_id(self.cx.opcode(c)), Some(GenericOp::Icmp | GenericOp::Fcmp)))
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
        if target_count != source_count {
            return Err("Unsupported X86 vector integer cast".into());
        }
        let signed = op == GenericOp::Sext;
        let (mut width, target_width) = (element_bits(source_element)?, element_bits(target_element)?);
        let block = self.parent(operation);
        if op == GenericOp::Trunc {
            if width == 32 && target_width == 16 && matchers::matches(self.cx, source, &[GenericOp::BuiltinCall]) {
                return Err("saturating truncations are not selected yet".into());
            }
            if vector_bits(&source_type)? == 256 {
                return Err("truncations of 256-bit vectors are not selected yet".into());
            }
        }
        let mut result = source;
        if width > target_width {
            let mut sign_bits = crate::isel::known_bits::num_sign_bits(self.cx, Some(self.source), source, 0);
            while width > target_width {
                let (halved, join) = self.halve_lanes(block, result, width, sign_bits)?;
                result = if width == 64 { halved } else { self.vector_binary(block, join, halved, halved)? };
                width /= 2;
                sign_bits = sign_bits.saturating_sub(width);
            }
            return Ok(self.selected_or_forward(result));
        }
        if width < target_width && self.policy.features.contains(FeatureSSE41) {
            // pmovsx/pmovzx extend the low lanes to any wider size at once.
            let letter = |w: u32| match w {
                8 => "B",
                16 => "W",
                32 => "D",
                _ => "Q",
            };
            let stem = if signed { "PMOVSX" } else { "PMOVZX" };
            let pair = format!("{}{}", letter(width), letter(target_width));
            if let Some(folded) = self.extend_load(operation, block, &format!("{stem}{pair}rm"), width, target_width)? {
                return Ok(folded);
            }
            let opcode = Opcode::by_name(&format!("{stem}{pair}rr")).ok_or("a pmovx form")?;
            return Ok(Selected::Value(self.vector_unary(block, opcode, "src", result, None)?));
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

    fn selected_or_forward(&self, value: ValueId) -> Selected {
        if self.is_selected(value) { Selected::Value(value) } else { Selected::Forward(value) }
    }

    /// The first step of truncating `width`-bit lanes to half the width in place, and the
    /// instruction that takes the new lanes of two registers into one: qwords move their low
    /// dwords down (`pshufd`), and wider lanes keep their low half as a signed number, which a
    /// signed saturating pack then keeps intact. Lanes with more than half their bits copies of
    /// the sign are such a number already.
    fn halve_lanes(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        width: u32,
        sign_bits: u32,
    ) -> Result<(ValueId, Opcode)> {
        if width == 64 {
            return Ok((self.vector_unary(block, PSHUFDri, "src1", value, Some(0x88))?, PUNPCKLQDQrr));
        }
        let (shift, sign, pack) =
            if width == 32 { (PSLLDri, PSRADri, PACKSSDWrr) } else { (PSLLWri, PSRAWri, PACKSSWBrr) };
        if sign_bits > width / 2 {
            return Ok((value, pack));
        }
        let value = self.vector_unary(block, shift, "src1", value, Some(i128::from(width / 2)))?;
        Ok((self.vector_unary(block, sign, "src1", value, Some(i128::from(width / 2)))?, pack))
    }

    /// `pmovsx`/`pmovzx` reading the lanes it extends from memory, where they are a load only it
    /// reads. The memory operand is as wide as the lanes of the whole register, without an
    /// alignment requirement; a load of fewer lanes stays a load of its own.
    fn extend_load(
        &mut self,
        operation: OperationId,
        block: crate::ir::BlockId,
        name: &str,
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
        let Some((load, address)) = self.match_load_address_operand(source, &Fold::default())? else {
            return Ok(None);
        };
        let opcode = self.form(Opcode::by_name(name).ok_or("a pmovx form")?)?;
        let state = self.state_input(load);
        let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        let builder = self.with_address(builder, "src", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// `size` bits (128 or 256): zero and all ones by their idioms, others from the function's
    /// constant pool.
    pub fn constant_bits(&mut self, bits: u128, bits_high: u128, size: u32) -> Result<ValueId> {
        let entry = self.entry;
        let all_ones = size == 128 && bits == u128::MAX || size == 256 && bits == u128::MAX && bits_high == u128::MAX;
        let zero = bits == 0 && (size == 128 || bits_high == 0);
        if zero || all_ones {
            let mut opcode = if zero { V_SET0 } else { V_SETALLONES };
            if size == 256 {
                opcode = ymm_form(opcode)?;
            }
            return Ok(self.build(MachineBuilder::new(opcode, entry))?.result("dst"));
        }
        let name = self.vector_pool_entry(bits, bits_high, size);
        let opcode = if size == 128 { MOVUPSrm } else { VMOVUPSYrm };
        let address = ConstantAddress { offset: 0, relocation: Relocation::RipRel, target: AddressTarget::Symbol(name) };
        // The pool never changes, so placement may move the load (the arbitrary state).
        let built = self.build(
            MachineBuilder::new(opcode, entry).state(Input::Empty).address("src", Address::constant(address)),
        )?;
        let arbitrary = self.arbitrary_state();
        self.cx.set_operand(built.empty[0], Some(arbitrary));
        Ok(built.result("dst"))
    }

    /// Intern `size` bits in the constant pool, aligned to their size; the symbol.
    fn vector_pool_entry(&mut self, low: u128, high: u128, size: u32) -> String {
        let hex = if size == 256 { format!("{high:032x}{low:032x}") } else { format!("{low:032x}") };
        let base = format!("const.{}.v{size}.{hex}", self.source.name);
        let (mut name, mut suffix) = (base.clone(), 0);
        loop {
            let taken = self.data.is_some_and(|d| d.named_global(name.as_bytes()).is_some());
            if !taken {
                break;
            }
            suffix += 1;
            name = format!("{base}.{suffix}");
        }
        let prefix = format!("@{name} =");
        let known = self.pool_entries.iter().any(|l| l.starts_with(&prefix))
            || self.source.constant_pool.as_deref().is_some_and(|p| p.lines().any(|l| l.trim_start().starts_with(&prefix)));
        if !known {
            let words: Vec<u64> = [low, high]
                .iter()
                .take(size as usize / 128)
                .flat_map(|half| [*half as u64, (*half >> 64) as u64])
                .collect();
            let lanes: Vec<String> = words.iter().map(|&w| format!("i64 {}", w as i64)).collect();
            self.pool_entries.push(format!(
                "@{name} = private unnamed_addr constant <{} x i64> <{}>, align {}",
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
        let bits = vector_bits(&ty)?;
        let size = if bits == 256 { 256 } else { 128 };
        let source = matchers::source(self.cx, result).ok_or("a constant without its text")?;
        let Some(crate::mir::DataValue::String(text)) = source.attributes.get("constant") else {
            return Err("a constant without its text".into());
        };
        let rest = text.split_once('>').map_or(text.as_str(), |(_, rest)| rest.trim());
        let rest = rest.trim();
        if matches!(rest, "zeroinitializer" | "undef" | "poison") {
            return Ok(Selected::Value(self.constant_bits(0, 0, size)?));
        }
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let Some(inner) = rest.strip_prefix('<').and_then(|r| r.strip_suffix('>')) else {
            return Err("this vector constant is not selected yet".into());
        };
        let mut value: u256 = [0; 2];
        for (lane, text) in inner.split(',').enumerate().take(count as usize) {
            let Some((_, literal)) = text.trim().split_once(' ') else { return Err("a vector lane without a type".into()) };
            let raw = match element {
                LlvmType::Integer(_) | LlvmType::Pointer { .. } => match literal.trim() {
                    "undef" | "poison" | "null" | "false" => 0,
                    "true" => 1,
                    other => other.parse::<i128>().map_err(|_| format!("unsupported vector lane {other}"))?,
                },
                LlvmType::Float | LlvmType::Double => match literal.trim() {
                    "undef" | "poison" => 0,
                    other => {
                        let llvm = element.to_llvm().ok_or("a float lane type")?;
                        crate::llvm_text::floating::parse_value_literal(&llvm, other)
                            .ok_or_else(|| format!("unsupported vector lane {other}"))? as i128
                    }
                },
                _ => return Err("Unsupported vector constant element".into()),
            };
            let mask = if width == 64 { u64::MAX as u128 } else { (1u128 << width) - 1 };
            let shifted = (raw as u128 & mask) << ((lane as u32 * width) % 128);
            value[(lane as u32 * width / 128) as usize] |= shifted;
        }
        Ok(Selected::Value(self.constant_bits(value[0], value[1], size)?))
    }

    // Loads and stores of vectors.

    /// The moves of a whole vector register or its low lanes, by size in bits.
    pub fn vector_load_opcode(bits: u32) -> Opcode {
        match bits {
            32 => MOVSSrm,
            64 => MOVSDrm,
            128 => MOVUPSrm,
            _ => VMOVUPSYrm,
        }
    }

    pub fn vector_store_opcode(bits: u32) -> Opcode {
        match bits {
            32 => MOVSSmr,
            64 => MOVSDmr,
            128 => MOVUPSmr,
            _ => VMOVUPSYmr,
        }
    }

    // Values.

    /// The rule for a value of vector type (or a cast between vectors and scalars), if there is
    /// one: None for everything else, which the scalar rules select (Python's
    /// `_isel_vectors.select_value` behind `_isel_specialized_value`).
    pub(super) fn select_vector_value(&mut self, operation: OperationId) -> Result<Option<Selected>> {
        let op = GenericOp::from_id(self.cx.opcode(operation));
        let result = self.cx.operation(operation).results().iter().copied().find(|&r| self.cx.value(r).ty != Type::State);
        let Some(result) = result else { return Ok(None) };
        let result_type = matchers::value_type(self.cx, result);
        if op == Some(GenericOp::Constant) {
            return Ok(None);
        }
        if op == Some(GenericOp::Bitcast) {
            let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
            if vector_shape(&result_type).is_some() || vector_shape(&matchers::value_type(self.cx, source)).is_some() {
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
            Some(GenericOp::InsertElement) => self.vector_insert(operation).map(Some),
            Some(GenericOp::Freeze) => {
                // Undef lanes are materialized as zero, so forwarding is stable.
                let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                Ok(Some(Selected::Forward(source)))
            }
            Some(GenericOp::Sdiv | GenericOp::Udiv | GenericOp::Srem | GenericOp::Urem) => Ok(None),
            Some(GenericOp::Load | GenericOp::BuiltinCall | GenericOp::Constant) => Ok(None),
            Some(GenericOp::Sext | GenericOp::Zext | GenericOp::Trunc) => {
                self.vector_integer_cast(operation, op.expect("an operation")).map(Some)
            }
            Some(
                GenericOp::Add | GenericOp::Sub | GenericOp::And | GenericOp::Or | GenericOp::Xor | GenericOp::Fadd
                | GenericOp::Fsub | GenericOp::Fmul | GenericOp::Fdiv,
            ) => self.vector_arithmetic(operation, op.expect("an operation"), &result_type).map(Some),
            Some(other) => Err(format!("the vector rule for g.{} is not selected yet", other.spelling())),
            None => Err("a vector operation outside the generic dialect".into()),
        }
    }

    fn vector_bitcast(&mut self, operation: OperationId) -> Result<Selected> {
        let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
        let result = matchers::result_value(self.cx, operation);
        let (source_type, target_type) = (matchers::value_type(self.cx, source), matchers::value_type(self.cx, result));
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
            if width == 32 { MOVDI2PDIrr } else { MOV64toPQIrr }
        } else if matches!(target_type, LlvmType::Integer(_)) {
            if width == 32 { MOVPDI2DIrr } else { MOVPQIto64rr }
        } else {
            // Floating scalars and vectors already occupy the low bits of an XMM.
            return Ok(Selected::Forward(source));
        };
        let block = self.parent(operation);
        let built = self.build(MachineBuilder::new(opcode, block).reg("src", self.vector_input(source)))?;
        Ok(Selected::Value(built.result("dst")))
    }

    /// Packed arithmetic and logic.
    fn vector_arithmetic(&mut self, operation: OperationId, op: GenericOp, ty: &LlvmType) -> Result<Selected> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let opcode = match op {
            GenericOp::Fadd => if width == 64 { ADDPDrr } else { ADDPSrr },
            GenericOp::Fsub => if width == 64 { SUBPDrr } else { SUBPSrr },
            GenericOp::Fmul => if width == 64 { MULPDrr } else { MULPSrr },
            GenericOp::Fdiv => if width == 64 { DIVPDrr } else { DIVPSrr },
            GenericOp::And => ANDPSrr,
            GenericOp::Or => ORPSrr,
            GenericOp::Xor => XORPSrr,
            GenericOp::Add => [PADDBrr, PADDWrr, PADDDrr, PADDQrr][[8, 16, 32, 64].iter().position(|&w| w == width).ok_or("lane width")?],
            GenericOp::Sub => [PSUBBrr, PSUBWrr, PSUBDrr, PSUBQrr][[8, 16, 32, 64].iter().position(|&w| w == width).ok_or("lane width")?],
            _ => return Err("Unsupported X86 vector arithmetic".into()),
        };
        let inputs = matchers::data_inputs(self.cx, operation);
        if op == GenericOp::Or {
            if let Some(blended) = self.blend(operation, &inputs, width)? {
                return Ok(Selected::Value(blended));
            }
        }
        if op == GenericOp::Sub
            && width == 64
            && self.policy.features.contains(FeatureSSE41)
            && matchers::matches(self.cx, inputs[0], &[GenericOp::Xor])
            && matchers::matches(self.cx, inputs[1], &[GenericOp::Ashr])
        {
            return Err("blended absolute values are not selected yet".into());
        }
        let block = self.parent(operation);
        if op == GenericOp::And {
            // `~m & b`, as blends of masks have it, is one andnps.
            for (negated, other) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
                if let Some(inner) = self.complemented(negated) {
                    return Ok(Selected::Value(self.vector_binary(block, ANDNPSrr, inner, other)?));
                }
            }
        }
        if let Some(folded) = self.fold_vector_load(operation, op, opcode, block, ty)? {
            return Ok(folded);
        }
        Ok(Selected::Value(self.vector_binary(block, opcode, inputs[0], inputs[1])?))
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
            let Some((_, LlvmType::Integer(bits))) = vector_shape(&ty) else { return false };
            let ones = (1u128 << bits) - 1;
            return matchers::int_lanes(self.cx, value)
                .is_some_and(|lanes| lanes.iter().all(|l| matches!(l, matchers::IntLane::Value(v) if *v == 0 || *v == ones)));
        }
        let Some(owner) = matchers::defining_op(self.cx, value) else { return false };
        match GenericOp::from_id(self.cx.opcode(owner)) {
            Some(GenericOp::Sext | GenericOp::Trunc) => {
                let source = matchers::operand_value(self.cx, self.cx.operation(owner).operands()[0]);
                let source_type = matchers::value_type(self.cx, source);
                if matches!(vector_shape(&source_type), Some((_, LlvmType::Integer(1)))) {
                    return true;
                }
                self.is_mask(source, depth + 1)
            }
            Some(GenericOp::And | GenericOp::Or | GenericOp::Xor) => {
                matchers::data_inputs(self.cx, owner).into_iter().all(|v| self.is_mask(v, depth + 1))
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
            let Some((_, LlvmType::Integer(bits))) = vector_shape(&ty) else { continue };
            let all = (1u128 << bits) - 1;
            let lanes = matchers::int_lanes(self.cx, ones);
            if lanes.is_some_and(|l| l.iter().all(|l| matches!(l, matchers::IntLane::Value(v) if *v == all))) {
                return Some(x);
            }
        }
        None
    }

    /// `(m & a) | (~m & b)` under a mask m as one blend: `blendvps` and `blendvpd` for dword and
    /// qword lanes, `pblendvb` otherwise, with SSE4.1 (the mask in XMM0) or their VEX forms.
    fn blend(&mut self, operation: OperationId, inputs: &[ValueId], width: u32) -> Result<Option<ValueId>> {
        let features = &self.policy.features;
        if !features.contains(FeatureSSE41) {
            return Ok(None);
        }
        let avx = features.contains(FeatureAVX);
        let (legacy, vex) = match width {
            32 => (BLENDVPSrr0, VBLENDVPSrrr),
            64 => (BLENDVPDrr0, VBLENDVPDrrr),
            _ => (PBLENDVBrr0, VPBLENDVBrrr),
        };
        let (x, y) = (inputs[0], inputs[1]);
        for (taken, other) in [(x, y), (y, x)] {
            let (Some(taken_op), Some(other_op)) = (
                matchers::defining_op(self.cx, taken).filter(|_| matchers::matches(self.cx, taken, &[GenericOp::And])),
                matchers::defining_op(self.cx, other).filter(|_| matchers::matches(self.cx, other, &[GenericOp::And])),
            ) else {
                continue;
            };
            let taken_inputs = matchers::data_inputs(self.cx, taken_op);
            let other_inputs = matchers::data_inputs(self.cx, other_op);
            for (m, a) in [(taken_inputs[0], taken_inputs[1]), (taken_inputs[1], taken_inputs[0])] {
                for (not_m, b) in [(other_inputs[0], other_inputs[1]), (other_inputs[1], other_inputs[0])] {
                    if self.complemented(not_m) != Some(m) || !self.is_mask(m, 0) {
                        continue;
                    }
                    let block = self.parent(operation);
                    let built = if avx {
                        let opcode = self.form(vex)?;
                        let (b, a, m) = (self.vector_input(b), self.vector_input(a), self.vector_input(m));
                        self.build(MachineBuilder::new(opcode, block).reg("src1", b).reg("src2", a).reg("src3", m))?
                    } else {
                        let (m, b, a) = (self.vector_input(m), self.vector_input(b), self.vector_input(a));
                        self.build(MachineBuilder::new(legacy, block).reg("xmm0", m).reg("src1", b).reg("src2", a))?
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
            GenericOp::Fadd | GenericOp::Fmul | GenericOp::Add | GenericOp::Mul | GenericOp::And | GenericOp::Or | GenericOp::Xor
        );
        let inputs = matchers::data_inputs(self.cx, operation);
        self.fold_binary_load(block, opcode, inputs[0], inputs[1], commutative, vector_bits(ty)?)
    }

    /// Whole-register reads folded into arithmetic or a comparison, which specifies the width of
    /// its inputs.
    fn fold_binary_load(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        lhs: ValueId,
        rhs: ValueId,
        commutative: bool,
        memory_bits: u32,
    ) -> Result<Option<Selected>> {
        let Some((_, memory)) = PACKED_MEMORY_FORMS.iter().find(|(from, _)| *from == opcode.name()) else {
            return Ok(None);
        };
        if memory_bits < 128 {
            return Ok(None);
        }
        let memory = self.form(Opcode::by_name(memory).ok_or("a memory form")?)?;
        let (lhs, matched) = self.match_binary_load_aligned(lhs, rhs, commutative)?;
        let Some((load, address)) = matched else { return Ok(None) };
        let state = self.state_input(load);
        let builder = MachineBuilder::new(memory, block).state(Input::Later(state)).reg("src1", Input::Later(lhs));
        let builder = self.with_address(builder, "src2", &address, false)?;
        let built = self.build(builder)?;
        self.map_state(load, Selected::Value(built.state().expect("the memory form's state")));
        Ok(Some(Selected::Value(built.result("dst"))))
    }

    /// A load of a whole vector that the one instruction reading it can do: SSE requires a
    /// 16-byte aligned memory operand, the VEX forms (AVX functions) do not.
    fn foldable_vector_load(&mut self, value: ValueId) -> Result<Option<(OperationId, super::address::AddressMatch)>> {
        let Some((load, address)) = self.match_load_address_operand(value, &Fold::default())? else { return Ok(None) };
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
    ) -> Result<(ValueId, Option<(OperationId, super::address::AddressMatch)>)> {
        let matched = self.foldable_vector_load(rhs)?;
        let rhs_independent = match &matched {
            Some((load, _)) => self.is_independent_load(*load),
            None => false,
        };
        if commutative && (matched.is_none() || rhs_independent) {
            if let Some((load, address)) = self.foldable_vector_load(lhs)? {
                if matched.is_none() || !self.is_independent_load(load) {
                    return Ok((rhs, Some((load, address))));
                }
            }
        }
        Ok((lhs, matched))
    }
}

#[allow(non_camel_case_types)]
type u256 = [u128; 2];
