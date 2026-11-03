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
use crate::mir::{GenericOp, LlvmType, Type};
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
        if op == Some(GenericOp::Bitcast) {
            let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
            if vector_shape(&result_type).is_some() || vector_shape(&matchers::value_type(self.cx, source)).is_some() {
                return self.vector_bitcast(operation).map(Some);
            }
        }
        if op == Some(GenericOp::ExtractElement) {
            return Err("extract_element is not selected yet".into());
        }
        if vector_shape(&result_type).is_none() {
            return Ok(None);
        }
        vector_bits(&result_type)?;
        match op {
            Some(GenericOp::Freeze) => {
                // Undef lanes are materialized as zero, so forwarding is stable.
                let source = matchers::operand_value(self.cx, self.cx.operation(operation).operands()[0]);
                Ok(Some(Selected::Forward(source)))
            }
            Some(GenericOp::Sdiv | GenericOp::Udiv | GenericOp::Srem | GenericOp::Urem) => Ok(None),
            Some(GenericOp::Load | GenericOp::BuiltinCall) => Ok(None),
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
        let Some((_, memory)) = PACKED_MEMORY_FORMS.iter().find(|(from, _)| *from == opcode.name()) else {
            return Ok(None);
        };
        if vector_bits(ty)? < 128 {
            return Ok(None);
        }
        let memory = self.form(Opcode::by_name(memory).ok_or("a memory form")?)?;
        let commutative = matches!(
            op,
            GenericOp::Fadd | GenericOp::Fmul | GenericOp::Add | GenericOp::Mul | GenericOp::And | GenericOp::Or | GenericOp::Xor
        );
        let inputs = matchers::data_inputs(self.cx, operation);
        let (lhs, matched) = self.match_binary_load_aligned(inputs[0], inputs[1], commutative)?;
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
