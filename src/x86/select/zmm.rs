//! Selections of 512-bit vectors beyond the EVEX forms of the 128-bit ones (Python's
//! `_zmm_shuffle`, `_extract_zmm_half`, `_broadcast_zmm`, `_zero_lane_zmm` and `_truncate_zmm`
//! in `x86/isel/_isel_vectors.py`), and those of AVX-512's mask registers: compares into them,
//! `kortest`, masked moves and blends.
use super::address::AddressMatch;
use super::fold::Fold;
use super::vectors::{element_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{ClassConstraint, GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::registers::{CLS_VR128X, CLS_VR256X, CLS_VR512, CLS_VR512_0_15, sub_xmm, sub_ymm};
use crate::x86::simd_intrinsics::{SimdKind, simd_intrinsic};
use crate::x86::vector_masks::mask_bits;
use crate::x86::vector_policy::{
    ZmmSubvector, zmm_shuffle_plan, zmm_subvector, zmm_truncation, zmm_zero_upper,
};

impl Selector<'_> {
    /// The shuffles of 512-bit vectors that vector legalization lets through (`zmm_operation()`
    /// in `x86/vector_zmm.rs`): broadcasts of a scalar, two 256-bit vectors joined
    /// (`vinserti64x4 $1`, the lower one read as the ZMM register around it), a 256-bit half
    /// taken out (`vextracti64x4`), lanes within one 128-bit part (`vextracti32x4` and a byte
    /// shift within the part), the low 128 or 256 bits kept with zeros above (`zmm_zero_upper()`),
    /// every second, fourth or eighth lane kept by a truncation of wider lanes
    /// (`zmm_truncation()`), the start of a narrow vector repeated (`zmm_unit_broadcast()`),
    /// another lane of one repeated (`zmm_lane_splat()`) and the lanes of one or two vectors that `zmm_shuffle_plan()` has a plan
    /// for.
    pub(super) fn zmm_shuffle(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        a: ValueId,
        b: ValueId,
        mask: &[Option<usize>],
    ) -> Result<Selected> {
        let ty = matchers::value_type(self.cx, a);
        if mask.iter().all(|lane| lane.is_none_or(|l| l == 0))
            && matchers::matches(self.cx, a, &[GenericOp::InsertElement])
            && matchers::int_constant(self.cx, matchers::input_value(self.cx, a, 2))
                .is_some_and(|c| *c == 0.into())
        {
            // A lane-zero insert can feed splats of several result widths. The insert selects
            // this path, but does not set the result class.
            let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
            let bits = element_bits(element)? as usize * mask.len();
            if bits == 256 {
                return Ok(Selected::Value(self.broadcast(block, a, &ty)?));
            }
            let wide = self.broadcast_zmm(block, a, &ty)?;
            if bits == 512 {
                return Ok(Selected::Value(wide));
            }
            let extract = self.build(
                MachineBuilder::new(VEXTRACTI32X4Zrri, block)
                    .reg("src1", wide)
                    .imm("idx", 0),
            )?;
            return Ok(Selected::Value(extract.result("dst")));
        }
        if let Some(unit) = crate::x86::vector_policy::zmm_unit_broadcast(
            self.cx,
            instruction,
            &self.policy.features,
        ) {
            return Ok(Selected::Value(self.unit_broadcast_zmm(
                block,
                instruction,
                a,
                &ty,
                unit,
            )?));
        }
        if let Some(lane) =
            crate::x86::vector_policy::zmm_lane_splat(self.cx, instruction, &self.policy.features)
        {
            return Ok(Selected::Value(self.lane_splat_value(block, a, lane, &ty)?));
        }
        if let Some(kept) = zmm_zero_upper(self.cx, instruction) {
            return Ok(Selected::Value(self.zero_upper_zmm(block, a, kept)?));
        }
        if let Some(wide) = zmm_truncation(self.cx, instruction, &self.policy.features) {
            let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
            let opcode = match (wide, element_bits(element)?) {
                (16, 8) => VPMOVWBZrr,
                (32, 8) => VPMOVDBZrr,
                (32, 16) => VPMOVDWZrr,
                (64, 8) => VPMOVQBZrr,
                (64, 16) => VPMOVQWZrr,
                (64, 32) => VPMOVQDZrr,
                _ => return Err("Unsupported truncation of a 512-bit vector".into()),
            };
            return Ok(Selected::Value(
                self.vector_unary(block, opcode, "src", a, None)?,
            ));
        }
        let subvector = zmm_subvector(self.cx, instruction);
        if subvector.is_none()
            && let Some(plan) = zmm_shuffle_plan(self.cx, instruction, &self.policy.features)
        {
            return self.emit_shuffle(block, instruction, &plan, [a, b]);
        }
        let first = match subvector {
            Some(ZmmSubvector::Join) => {
                let (first, second) = (self.vector_input(a), self.vector_input(b));
                let built = self.build(
                    MachineBuilder::new(VINSERTI64X4Zrri, block)
                        .reg("src1", first)
                        .reg("src2", second)
                        .imm("src3", 1),
                )?;
                // The lower half is the YMM register inside the result's ZMM one.
                let properties = self
                    .cx
                    .properties_mut::<OperationProperties>(built.op)
                    .expect("MIR properties");
                let mut constraint = ClassConstraint::new(CLS_VR256X);
                constraint.outer = Some(CLS_VR512);
                properties.operand_constraints[0] = Some(Type::Class(constraint));
                return Ok(Selected::Value(built.result("dst")));
            }
            Some(ZmmSubvector::From(first)) => first,
            None => return Err("Unsupported shuffle of 512-bit vectors".into()),
        };
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)? as usize;
        if width * mask.len() == 256 {
            return Ok(Selected::Value(self.extract_zmm_half(
                block,
                a,
                first != 0,
            )?));
        }
        let part = 128 / width;
        let quarter = self.extract_quarter(block, a, (first / part) as u64)?;
        if first % part == 0 {
            return Ok(Selected::Value(quarter));
        }
        let outer = (self.ymm, self.zmm);
        (self.ymm, self.zmm) = (false, false);
        let shifted = self.shift_bytes(block, quarter, (first % part * width / 8) as u32, false);
        (self.ymm, self.zmm) = outer;
        Ok(Selected::Value(shifted?))
    }

    /// 128 bits of the 512-bit `value`, `vextracti32x4 $part`.
    pub(super) fn extract_quarter(
        &mut self,
        block: BlockId,
        value: ValueId,
        part: u64,
    ) -> Result<ValueId> {
        let input = self.vector_input(value);
        let built = self.build(
            MachineBuilder::new(VEXTRACTI32X4Zrri, block)
                .reg("src1", input)
                .imm("idx", part.into()),
        )?;
        Ok(built.result("dst"))
    }

    /// The low `kept` bits (128 or 256) of the 512-bit `value`, zeros above: `vmovdqa` of its XMM
    /// or YMM register, a VEX move that zeroes the ZMM register above it, put into a zeroed ZMM
    /// register (`vinserti32x4 $0`, which x86_combine removes, or `vinserti64x4 $0`).
    fn zero_upper_zmm(&mut self, block: BlockId, value: ValueId, kept: u32) -> Result<ValueId> {
        let opcode = if kept == 128 { VMOVDQArr } else { VMOVDQAYrr };
        let input = self.vector_input(value);
        let built = self.build(MachineBuilder::new(opcode, block).reg("src", input))?;
        // A VEX instruction reads the low part of one of zmm0 to zmm15.
        let mut constraint = ClassConstraint::new(CLS_VR512_0_15);
        constraint.subregister = Some(if kept == 128 { sub_xmm } else { sub_ymm });
        self.cx
            .properties_mut::<OperationProperties>(built.op)
            .expect("MIR properties")
            .operand_constraints[0] = Some(Type::Class(constraint));
        let low = built.result("dst");
        let insert = if kept == 128 {
            VINSERTI32X4Zrri
        } else {
            VINSERTI64X4Zrri
        };
        let zero = self.constant_bits(0, 0, 512)?;
        Ok(self
            .build(
                MachineBuilder::new(insert, block)
                    .reg("src1", Input::Now(zero))
                    .reg("src2", Input::Now(low))
                    .imm("src3", 0),
            )?
            .result("dst"))
    }

    /// The lower or upper 256 bits of the 512-bit `value`, `vextracti64x4`.
    pub(super) fn extract_zmm_half(
        &mut self,
        block: BlockId,
        value: ValueId,
        upper: bool,
    ) -> Result<ValueId> {
        let input = self.vector_input(value);
        let built = self.build(
            MachineBuilder::new(VEXTRACTI64X4Zrri, block)
                .reg("src1", input)
                .imm("idx", i128::from(upper)),
        )?;
        Ok(built.result("dst"))
    }

    /// The first `unit` bits of the vector `value` of at most 128 bits in every `unit` bits of a
    /// ZMM register (`zmm_unit_broadcast()`): from memory where a load of just those bits that
    /// only the shuffle reads gives it (`vpbroadcastd (%rdi), %zmm0`, `vbroadcasti32x4`), else
    /// from its XMM register (`vpbroadcastd`, `vshufi64x2 $0` of the ZMM register around it for
    /// 128 bits). Lanes of floats take `vbroadcastss` and `vbroadcastsd` where the unit is one
    /// lane.
    fn unit_broadcast_zmm(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        value: ValueId,
        ty: &LlvmType,
        unit: u32,
    ) -> Result<ValueId> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let floating =
            matches!(element, LlvmType::Float | LlvmType::Double) && unit == element_bits(element)?;
        let found = if super::vectors::vector_bits(ty)? == unit {
            let fold = Fold {
                hoist_consumer: Some(instruction),
                ..Fold::default()
            };
            self.match_load_address_operand(value, &fold)?
        } else {
            None
        };
        if let Some((load, address)) = found {
            let opcode = match unit {
                8 => VPBROADCASTBZrm,
                16 => VPBROADCASTWZrm,
                32 if floating => VBROADCASTSSZrm,
                32 => VPBROADCASTDZrm,
                64 if floating => VBROADCASTSDZrm,
                64 => VPBROADCASTQZrm,
                _ => VBROADCASTI32X4Zrm,
            };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("dst"));
        }
        if unit < 128 {
            let opcode = match unit {
                8 => VPBROADCASTBZrr,
                16 => VPBROADCASTWZrr,
                32 if floating => VBROADCASTSSZrr,
                32 => VPBROADCASTDZrr,
                64 if floating => VBROADCASTSDZrr,
                _ => VPBROADCASTQZrr,
            };
            let source = self.vector_input(value);
            let built = self.build(MachineBuilder::new(opcode, block).reg("src", source))?;
            return Ok(built.result("dst"));
        }
        let (first, second) = (self.vector_input(value), self.vector_input(value));
        let built = self.build(
            MachineBuilder::new(VSHUFI64X2Zrri, block)
                .reg("src1", first)
                .reg("src2", second)
                .imm("src3", 0),
        )?;
        // Both read the XMM register inside a ZMM one.
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(built.op)
            .expect("MIR properties");
        for index in 0..2 {
            let mut constraint = ClassConstraint::new(CLS_VR128X);
            constraint.outer = Some(CLS_VR512);
            properties.operand_constraints[index] = Some(Type::Class(constraint));
        }
        Ok(built.result("dst"))
    }

    /// The scalar that `insert` puts into lane 0, in every lane of a ZMM register: from memory
    /// where it is loaded, from its XMM register for floating point, from its general register
    /// for integers, as LLVM's `vpbroadcastd %ebp, %zmm0`.
    fn broadcast_zmm(&mut self, block: BlockId, insert: ValueId, ty: &LlvmType) -> Result<ValueId> {
        let scalar = matchers::input_value(self.cx, insert, 1);
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        if let Some((load, address)) = self.match_load_address_operand(scalar, &Fold::default())? {
            let opcode = match (width, floating) {
                (8, _) => VPBROADCASTBZrm,
                (16, _) => VPBROADCASTWZrm,
                (32, true) => VBROADCASTSSZrm,
                (32, false) => VPBROADCASTDZrm,
                (64, true) => VBROADCASTSDZrm,
                _ => VPBROADCASTQZrm,
            };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("dst"));
        }
        if floating {
            let opcode = if width == 32 {
                VBROADCASTSSZrr
            } else {
                VBROADCASTSDZrr
            };
            return self.register_move(block, opcode, scalar);
        }
        let opcode = match width {
            8 => VPBROADCASTBrZrr,
            16 => VPBROADCASTWrZrr,
            32 => VPBROADCASTDrZrr,
            _ => VPBROADCASTQrZrr,
        };
        self.register_move(block, opcode, scalar)
    }

    /// `scalar` in lane 0 of a 512-bit vector of zeros: a VEX move into an XMM register, which
    /// zeroes the rest of the ZMM register, and that put into a zeroed ZMM register
    /// (`vinserti32x4 $0`), which x86_combine removes, as LLVM's SUBREG_TO_REG needs no
    /// instruction.
    pub(super) fn zero_lane_zmm(
        &mut self,
        block: BlockId,
        scalar: ValueId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let low = if matches!(element, LlvmType::Float | LlvmType::Double) {
            // The scalar's lane 0 into a zeroed XMM register.
            let zero = self.constant_bits(0, 0, 128)?;
            let opcode = if width == 32 {
                VBLENDPSrri
            } else {
                VBLENDPDrri
            };
            let input = self.vector_input(scalar);
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(zero))
                    .reg("src2", input)
                    .imm("src3", 1),
            )?
            .result("dst")
        } else if matches!(width, 32 | 64) {
            let opcode = if width == 64 {
                VMOV64toPQIrr
            } else {
                VMOVDI2PDIrr
            };
            self.register_move(block, opcode, scalar)?
        } else {
            return Err("Unsupported lane width for a 512-bit insert".into());
        };
        let zero = self.constant_bits(0, 0, 512)?;
        let built = self.build(
            MachineBuilder::new(VINSERTI32X4Zrri, block)
                .reg("src1", Input::Now(zero))
                .reg("src2", Input::Now(low))
                .imm("src3", 0),
        )?;
        Ok(built.result("dst"))
    }

    /// A truncation of a 512-bit vector: one AVX-512 `vpmov*`, which keeps the low bits of each
    /// lane; a clamp of dwords to the signed word range, `vpmovsdw`, which saturates instead, as
    /// LLVM's `detectSSatPattern()`.
    pub(super) fn truncate_zmm(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        width: u32,
        target_width: u32,
    ) -> Result<ValueId> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        if let Some(clamped) = self.signed_pack_source(instruction)
            && clamped != source
        {
            return self.vector_unary(block, VPMOVSDWZrr, "src", clamped, None);
        }
        let opcode = match (width, target_width) {
            (16, 8) => VPMOVWBZrr,
            (32, 8) => VPMOVDBZrr,
            (32, 16) => VPMOVDWZrr,
            (64, 8) => VPMOVQBZrr,
            (64, 16) => VPMOVQWZrr,
            (64, 32) => VPMOVQDZrr,
            _ => return Err("Unsupported truncation of a 512-bit vector".into()),
        };
        self.vector_unary(block, opcode, "src", source, None)
    }
}

/// The predicates of AVX-512's compares of floating-point lanes into a mask register, as LLVM's
/// X86 lowering takes them for each condition (Python's `_EVEX_FLOAT_PREDICATES`).
fn evex_float_predicate(predicate: Predicate) -> Option<i128> {
    Some(match predicate {
        Predicate::Oeq => 0x00,
        Predicate::Olt => 0x01,
        Predicate::Ole => 0x02,
        Predicate::Uno => 0x03,
        Predicate::Une => 0x04,
        Predicate::Uge => 0x05,
        Predicate::Ugt => 0x06,
        Predicate::Ord => 0x07,
        Predicate::Ueq => 0x08,
        Predicate::Ult => 0x09,
        Predicate::Ule => 0x0A,
        Predicate::FcmpFalse => 0x0B,
        Predicate::One => 0x0C,
        Predicate::Oge => 0x0D,
        Predicate::Ogt => 0x0E,
        Predicate::FcmpTrue => 0x0F,
        _ => return None,
    })
}

/// Those of integer lanes, `vpcmp` for signed ones and `vpcmpu` for unsigned (Python's
/// `_EVEX_INTEGER_PREDICATES`).
fn evex_integer_predicate(predicate: Predicate) -> Option<(i128, bool)> {
    Some(match predicate {
        Predicate::Eq => (0, false),
        Predicate::Ne => (4, false),
        Predicate::Slt => (1, false),
        Predicate::Sle => (2, false),
        Predicate::Sge => (5, false),
        Predicate::Sgt => (6, false),
        Predicate::Ult => (1, true),
        Predicate::Ule => (2, true),
        Predicate::Uge => (5, true),
        Predicate::Ugt => (6, true),
        _ => return None,
    })
}

/// The predicate that holds of the operands swapped where one holds (Python's
/// `_SWAPPED_PREDICATES`).
fn swapped_predicate(predicate: Predicate) -> Predicate {
    match predicate {
        Predicate::Olt => Predicate::Ogt,
        Predicate::Ogt => Predicate::Olt,
        Predicate::Ole => Predicate::Oge,
        Predicate::Oge => Predicate::Ole,
        Predicate::Ult => Predicate::Ugt,
        Predicate::Ugt => Predicate::Ult,
        Predicate::Ule => Predicate::Uge,
        Predicate::Uge => Predicate::Ule,
        Predicate::Slt => Predicate::Sgt,
        Predicate::Sgt => Predicate::Slt,
        Predicate::Sle => Predicate::Sge,
        Predicate::Sge => Predicate::Sle,
        other => other,
    }
}

/// The index of a lane width in the tables of byte, word, dword and qword forms.
fn width_index(width: u32) -> Result<usize> {
    [8, 16, 32, 64]
        .iter()
        .position(|&w| w == width)
        .ok_or_else(|| format!("lane width {width}"))
}

/// The `COMPRESS` or `EXPAND` instruction for vectors of `ty`.
fn compress_opcode(ty: &LlvmType, kind: &str, suffix: &str) -> Result<Opcode> {
    let (_, element) = vector_shape(ty).ok_or("not a vector")?;
    let stem = match (
        element_bits(element)?,
        matches!(element, LlvmType::Integer(_)),
    ) {
        (8, true) => "VP{}B",
        (16, true) => "VP{}W",
        (32, true) => "VP{}D",
        (64, true) => "VP{}Q",
        (32, false) => "V{}PS",
        _ => "V{}PD",
    };
    let width = match crate::x86::compress_expand::vector_bits(ty) {
        128 => "Z128",
        256 => "Z256",
        _ => "Z",
    };
    let name = format!("{}{width}{suffix}", stem.replace("{}", kind));
    Opcode::by_name(&name).ok_or_else(|| format!("no instruction {name}"))
}

/// `vpmovm2*`: each lane all ones where its bit of the mask register is set.
const MASK_TO_LANES: [Opcode; 4] = [VPMOVM2BZrk, VPMOVM2WZrk, VPMOVM2DZrk, VPMOVM2QZrk];

impl Selector<'_> {
    /// A lane of a 512-bit vector, from the 128 bits that hold it (`vextracti32x4`).
    pub(super) fn extract_zmm(
        &mut self,
        block: BlockId,
        source: ValueId,
        ty: &LlvmType,
        index: Option<u64>,
    ) -> Result<Selected> {
        let (count, _) = vector_shape(ty).ok_or("not a vector")?;
        let lanes = count / 4;
        let part = index.map_or(0, |i| i / lanes);
        let quarter = self.extract_quarter(block, source, part)?;
        let outer = (self.ymm, self.zmm);
        (self.ymm, self.zmm) = (false, false);
        let result = self.extract_lane(block, quarter, ty, lanes, index.map(|i| i % lanes));
        (self.ymm, self.zmm) = outer;
        result
    }

    /// A chain of inserts into a 512-bit vector, inserts that only the next one reads, as
    /// `insert_ymm()` builds one of 256 bits: each 128-bit part with lanes to set in an XMM
    /// register, from that part of the chain's first vector (`vextracti32x4`) or from nothing,
    /// put into that vector or a zeroed register (`vinserti32x4`).
    pub(super) fn insert_zmm(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (count, element) = vector_shape(ty).ok_or("not a vector")?;
        let lanes = count / 4;
        let mut scalars: Vec<(u64, ValueId)> = Vec::new();
        let mut current = matchers::result_value(self.cx, instruction);
        let source;
        loop {
            let operation = matchers::defining_op(self.cx, current).expect("an insert");
            let index = self
                .constant_lane(operation)
                .ok_or("a constant lane index")?;
            let parts = matchers::data_inputs(self.cx, operation);
            let (next, scalar) = (parts[0], parts[1]);
            if !scalars.iter().any(|(i, _)| *i == index) {
                scalars.push((index, scalar));
            }
            let chained = matchers::matches(self.cx, next, &[GenericOp::InsertElement]) && {
                let insert = matchers::defining_op(self.cx, next).expect("an insert");
                self.constant_lane(insert).is_some()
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
        let mut result = if undefined {
            Some(self.constant_bits(0, 0, 512)?)
        } else {
            None
        };
        let part_type = LlvmType::Vector {
            count: lanes,
            scalable: false,
            element: Box::new(element.clone()),
        };
        for part in 0..4 {
            let mut indices: Vec<u64> = scalars
                .iter()
                .map(|(i, _)| *i)
                .filter(|i| i / lanes == part)
                .collect();
            if indices.is_empty() {
                continue;
            }
            indices.sort_unstable();
            let outer = (self.ymm, self.zmm);
            (self.ymm, self.zmm) = (false, false);
            let built = (|| -> Result<ValueId> {
                let mut quarter = if undefined {
                    self.constant_bits(0, 0, 128)?
                } else {
                    let input = self.vector_input(source);
                    self.build(
                        MachineBuilder::new(VEXTRACTI32X4Zrri, block)
                            .reg("src1", input)
                            .imm("idx", i128::from(part)),
                    )?
                    .result("dst")
                };
                for i in indices {
                    let scalar = scalars.iter().find(|(k, _)| *k == i).expect("a scalar").1;
                    quarter = self.insert_lane(block, quarter, scalar, &part_type, i % lanes)?;
                }
                Ok(quarter)
            })();
            (self.ymm, self.zmm) = outer;
            let quarter = built?;
            let first = match result {
                None => self.vector_input(source),
                Some(r) => Input::Now(r),
            };
            let second = self.vector_input(quarter);
            let put = self.build(
                MachineBuilder::new(VINSERTI32X4Zrri, block)
                    .reg("src1", first)
                    .reg("src2", second)
                    .imm("src3", i128::from(part)),
            )?;
            result = Some(put.result("dst"));
        }
        result.ok_or_else(|| "an insert chain without lanes".to_string())
    }

    /// The constant lane index of an `insertelement`, none for a variable one.
    fn constant_lane(&self, operation: OperationId) -> Option<u64> {
        let last = *self.cx.operation(operation).operands().last()?;
        matchers::int_constant(self.cx, matchers::operand_value(self.cx, last))
            .and_then(num_traits::ToPrimitive::to_u64)
    }

    /// The mask of a compare of 512-bit vectors: into a mask register, its lanes from there
    /// (`vpmovm2*`).
    pub(super) fn select_mask_zmm(
        &mut self,
        block: BlockId,
        compare: OperationId,
        width: u32,
    ) -> Result<ValueId> {
        let mask = self.compare_into_mask(compare)?;
        self.register_move(block, MASK_TO_LANES[width_index(width)?], mask)
    }

    /// The mask register of a compare of 512-bit vectors, a bit per lane: `vcmpps`/`vcmppd` or
    /// `vpcmp`/`vpcmpu` with the predicate as immediate. Every predicate is one instruction, as no
    /// lane of the mask is needed but its bit. It is made once, in the compare's block, which
    /// dominates every reader: a test of any lane in a loop and the search for the first lane
    /// after it share it, as LLVM's do (`Selector::mask_registers`).
    pub(super) fn compare_into_mask(&mut self, compare: OperationId) -> Result<ValueId> {
        if let Some(&known) = self.mask_registers.get(&compare) {
            return Ok(known);
        }
        let block = self.parent(compare);
        let mask = self.compare_into_mask_in(block, compare)?;
        self.mask_registers.insert(compare, mask);
        Ok(mask)
    }

    /// The mask register of VFPCLASSPS/PD, the `Classify` calls of `simd_intrinsic()`, made once in
    /// the call's block as that of a compare is. A load of the source that only the call reads is
    /// the memory operand.
    pub(super) fn classify_into_mask(&mut self, call: OperationId) -> Result<ValueId> {
        if let Some(&known) = self.mask_registers.get(&call) {
            return Ok(known);
        }
        let arguments = matchers::call_arguments(self.cx, call);
        let classes = matchers::int_constant(self.cx, arguments[1])
            .ok_or("vfpclass needs a constant immediate")?;
        let classes = i128::try_from(classes & num_bigint::BigInt::from(0xFF)).expect("a byte");
        let name = matchers::callee_name(self.cx, call).unwrap_or_default();
        let op = simd_intrinsic(&name).ok_or("a classification")?.op;
        let block = self.parent(call);
        let fold = Fold {
            hoist_consumer: Some(call),
            ..Fold::default()
        };
        let mask =
            if let Some((load, address)) = self.foldable_vector_load_with(arguments[0], &fold)? {
                let stem = op.name().strip_suffix("ri").expect("of a register");
                let memory = Opcode::by_name(&format!("{stem}mi")).expect("its memory form");
                let state = self.state_input(load);
                let builder = MachineBuilder::new(memory, block)
                    .imm("src2", classes)
                    .state(Input::Later(state));
                let builder = self.with_address(builder, "src1", &address, false)?;
                let built = self.build(builder)?;
                let state = built.state().expect("the memory form's state");
                self.map_state(load, Selected::Value(state));
                built.result("dst")
            } else {
                let source = self.vector_input(arguments[0]);
                let builder = MachineBuilder::new(op, block).imm("src2", classes);
                self.build(builder.reg("src1", source))?.result("dst")
            };
        self.mask_registers.insert(call, mask);
        Ok(mask)
    }

    /// The `Classify` call whose mask register has the low `lanes` bits of the integer `value`, all
    /// that an instruction under the mask reads: `value` is the call's result, maybe in the wider
    /// register that scalar legalization gave it. An extension from fewer bits than the call has
    /// lanes clears some of them, such as the upper eight of `zext (trunc i16 %m to i8) to i16`, and
    /// is the call's mask only where the instruction does not read them.
    fn classified(&self, mut value: ValueId, lanes: u32) -> Option<OperationId> {
        let mut cleared = lanes;
        while matchers::matches(self.cx, value, &[GenericOp::Zext, GenericOp::Trunc]) {
            let extends = matchers::matches(self.cx, value, &[GenericOp::Zext]);
            value = matchers::input_value(self.cx, value, 0);
            if extends && let LlvmType::Integer(bits) = matchers::value_type(self.cx, value) {
                cleared = cleared.min(bits);
            }
        }
        if !matchers::matches(self.cx, value, &[GenericOp::BuiltinCall]) {
            return None;
        }
        let call = matchers::defining_op(self.cx, value)?;
        let intrinsic = simd_intrinsic(&matchers::callee_name(self.cx, call)?)?;
        if intrinsic.kind != SimdKind::Classify {
            return None;
        }
        // VFPCLASS clears the bits above its lanes.
        let (classes, _) = vector_shape(&intrinsic.arguments[0])?;
        (u64::from(lanes).min(classes) <= u64::from(cleared)).then_some(call)
    }

    fn compare_into_mask_in(&mut self, block: BlockId, compare: OperationId) -> Result<ValueId> {
        let inputs = matchers::data_inputs(self.cx, compare);
        let (mut a, mut b) = (inputs[0], inputs[1]);
        let ty = matchers::value_type(self.cx, a);
        let (_, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let GenericProps::Compare(props) = matchers::generic(self.cx, compare).clone() else {
            return Err("a comparison without its predicate".into());
        };
        let mut predicate = props.pred;
        // The second operand from memory where it is a load only this reads; the first one so
        // with the operands swapped.
        let fold = Fold {
            hoist_consumer: Some(compare),
            ..Fold::default()
        };
        let mut matched = self.foldable_vector_load_with(b, &fold)?;
        if matched.is_none() {
            matched = self.foldable_vector_load_with(a, &fold)?;
            if matched.is_some() {
                (a, b) = (b, a);
                predicate = swapped_predicate(predicate);
            }
        }
        let _ = b;
        let memory = matched.is_some();
        let (opcode, code) = if GenericOp::from_id(self.cx.opcode(compare)) == Some(GenericOp::Fcmp)
        {
            let code = evex_float_predicate(predicate)
                .ok_or_else(|| format!("Unsupported vector fcmp predicate {predicate:?}"))?;
            let opcode = match (width == 32, memory) {
                (true, false) => VCMPPSZrri,
                (true, true) => VCMPPSZrmi,
                (false, false) => VCMPPDZrri,
                (false, true) => VCMPPDZrmi,
            };
            (opcode, code)
        } else {
            let (code, unsigned) = evex_integer_predicate(predicate)
                .ok_or_else(|| format!("Unsupported vector icmp predicate {predicate:?}"))?;
            let index = width_index(width)?;
            let opcode = match (unsigned, memory) {
                (false, false) => [VPCMPBZrri, VPCMPWZrri, VPCMPDZrri, VPCMPQZrri][index],
                (false, true) => [VPCMPBZrmi, VPCMPWZrmi, VPCMPDZrmi, VPCMPQZrmi][index],
                (true, false) => [VPCMPUBZrri, VPCMPUWZrri, VPCMPUDZrri, VPCMPUQZrri][index],
                (true, true) => [VPCMPUBZrmi, VPCMPUWZrmi, VPCMPUDZrmi, VPCMPUQZrmi][index],
            };
            (opcode, code)
        };
        if let Some((load, address)) = matched {
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state))
                .reg("src1", Input::Later(a))
                .imm("cc", code);
            let builder = self.with_address(builder, "src2", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("dst"));
        }
        let (a, b) = (self.vector_input(a), self.vector_input(b));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", a)
                .reg("src2", b)
                .imm("cc", code),
        )?;
        Ok(built.result("dst"))
    }

    /// The mask register with the sign bit of each lane of the vector `value`: that of
    /// the compare whose mask `value` is, made in the mask register directly, a constant's bits
    /// through a general register (`kmov`), the integer's of lanes made of one (`MASK_LANES`, of
    /// the same or another lane width), else `vpmov*2m` of it.
    pub(super) fn mask_register(&mut self, block: BlockId, value: ValueId) -> Result<ValueId> {
        let mut source = value;
        while let Some(inner) = self.cast_lanes(source) {
            source = inner;
        }
        let mut lanes = source;
        while let Some(same) = self.same_mask_lanes(lanes) {
            lanes = same;
        }
        let ty = matchers::value_type(self.cx, value);
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let size = u64::from(width) * count;
        if size >= 128 && matchers::matches(self.cx, lanes, &[GenericOp::BuiltinCall]) {
            let call = matchers::defining_op(self.cx, lanes).expect("a call");
            if matchers::callee_name(self.cx, call)
                .is_some_and(|name| crate::x86::vector_masks::mask_lanes(&name).is_some())
            {
                // The integer's bits are the mask register's; an instruction ignores those
                // above its vector's lanes.
                return self.bits_into_mask(block, call);
            }
        }
        if let Some(bits) = self.constant_mask_bits(value) {
            let lanes = count;
            let movement = match lanes {
                8 => KMOVBkr,
                16 => KMOVWkr,
                32 => KMOVDkr,
                _ => KMOVQkr,
            };
            let load = if lanes == 64 { MOV64ri } else { MOV32ri };
            let entry = self.entry;
            let loaded = self
                .build(MachineBuilder::new(load, entry).imm("src", bits as i128))?
                .result("dst");
            return self.register_move(block, movement, loaded);
        }
        let source_type = matchers::value_type(self.cx, source);
        let (_, source_element) = vector_shape(&source_type).ok_or("not a vector")?;
        if size == 512
            && matchers::matches(self.cx, source, &[GenericOp::Sext])
            && element_bits(source_element)? == width
        {
            let input = matchers::input_value(self.cx, source, 0);
            if let Some(compare) = matchers::defining_op(self.cx, input)
                && matches!(
                    GenericOp::from_id(self.cx.opcode(compare)),
                    Some(GenericOp::Icmp | GenericOp::Fcmp)
                )
            {
                return self.compare_into_mask(compare);
            }
        }
        let mut value = value;
        if size == 64 {
            // The masked move still names an XMM. Keep the unused upper lanes inactive even when
            // the vector register holding the input has unspecified bits above its low qword.
            value = self.register_move(block, VMOVZPQILo2PQIrr, value)?;
        }
        let opcode = match (width, size.max(128)) {
            (8, 128) => VPMOVB2MZ128kr,
            (8, 256) => VPMOVB2MZ256kr,
            (8, 512) => VPMOVB2MZkr,
            (16, 128) => VPMOVW2MZ128kr,
            (16, 256) => VPMOVW2MZ256kr,
            (16, 512) => VPMOVW2MZkr,
            (32, 128) => VPMOVD2MZ128kr,
            (32, 256) => VPMOVD2MZ256kr,
            (32, 512) => VPMOVD2MZkr,
            (64, 128) => VPMOVQ2MZ128kr,
            (64, 256) => VPMOVQ2MZ256kr,
            (64, 512) => VPMOVQ2MZkr,
            _ => return Err(format!("no mask of {size} bits of {width}-bit lanes")),
        };
        self.register_move(block, opcode, value)
    }

    /// The mask whose lanes `value`, a mask of integer lanes of all ones or zeros, has from lane 0
    /// on, at another width or as the low lanes of it.
    fn same_mask_lanes(&self, value: ValueId) -> Option<ValueId> {
        if matchers::matches(self.cx, value, &[GenericOp::Trunc, GenericOp::Sext]) {
            let source = matchers::input_value(self.cx, value, 0);
            let ty = matchers::value_type(self.cx, source);
            // The extension of a compare's `<N x i1>` is the mask itself.
            return vector_shape(&ty)
                .is_some_and(|(_, element)| *element != LlvmType::Integer(1))
                .then_some(source);
        }
        if matchers::matches(self.cx, value, &[GenericOp::ShuffleVector]) {
            let order = matchers::vector_mask(self.cx, value)?;
            let source = matchers::input_value(self.cx, value, 0);
            let ty = matchers::value_type(self.cx, source);
            let (count, _) = vector_shape(&ty)?;
            return (order.len() as u64 <= count
                && order
                    .iter()
                    .enumerate()
                    .all(|(i, lane)| lane.is_none_or(|lane| lane == i)))
            .then_some(source);
        }
        None
    }

    /// The sign bits of the lanes of constant `value`, lane 0 in bit 0; none where `value` is not
    /// a constant of integer lanes.
    fn constant_mask_bits(&self, value: ValueId) -> Option<u64> {
        if !matchers::matches(self.cx, value, &[GenericOp::Constant]) {
            return None;
        }
        if matchers::is_zeroinitializer(self.cx, value) {
            return Some(0);
        }
        let ty = matchers::value_type(self.cx, value);
        let (_, element) = vector_shape(&ty)?;
        let &LlvmType::Integer(width) = element else {
            return None;
        };
        let lanes = matchers::int_lanes(self.cx, value)?;
        let mut bits = 0u64;
        for (k, lane) in lanes.iter().enumerate() {
            let matchers::IntLane::Value(v) = lane else {
                return None;
            };
            if (v >> (width - 1)) & 1 != 0 {
                bits |= 1 << k;
            }
        }
        Some(bits)
    }

    /// `MASK_LANES`: `kmov` of the integer into a mask register, `vpmovm2*` of that.
    pub(super) fn mask_lanes_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<ValueId> {
        let block = self.parent(call);
        let (width, lanes) =
            crate::x86::vector_masks::mask_lanes(name).ok_or("a MASK_LANES intrinsic")?;
        let mask = self.bits_into_mask(block, call)?;
        let opcode = match (width, width * lanes) {
            (8, 128) => VPMOVM2BZ128rk,
            (8, 256) => VPMOVM2BZ256rk,
            (8, _) => VPMOVM2BZrk,
            (16, 128) => VPMOVM2WZ128rk,
            (16, 256) => VPMOVM2WZ256rk,
            (16, _) => VPMOVM2WZrk,
            (32, 128) => VPMOVM2DZ128rk,
            (32, 256) => VPMOVM2DZ256rk,
            (32, _) => VPMOVM2DZrk,
            (_, 128) => VPMOVM2QZ128rk,
            (_, 256) => VPMOVM2QZ256rk,
            _ => VPMOVM2QZrk,
        };
        self.register_move(block, opcode, mask)
    }

    /// The mask register with the bits of the integer of `MASK_LANES` call `call`: `kmov` from a
    /// general register, which scalar legalization made 32 bits wide for an integer of fewer.
    fn bits_into_mask(&mut self, block: BlockId, call: OperationId) -> Result<ValueId> {
        let name = matchers::callee_name(self.cx, call).unwrap_or_default();
        let (_, bits) =
            crate::x86::vector_masks::mask_lanes(&name).ok_or("a MASK_LANES intrinsic")?;
        let source = matchers::call_arguments(self.cx, call)[0];
        if let Some(classified) = self.classified(source, bits) {
            return self.classify_into_mask(classified);
        }
        let opcode = match bits {
            16 => KMOVWkr,
            32 => KMOVDkr,
            64 => KMOVQkr,
            _ => KMOVBkr,
        };
        self.register_move(block, opcode, source)
    }

    /// `MASK_BITS`: the mask register of the vector, `kmov` to a general register.
    pub(super) fn mask_bits(&mut self, call: OperationId, name: &str) -> Result<ValueId> {
        let block = self.parent(call);
        let value = matchers::call_arguments(self.cx, call)[0];
        let (_, bits) = mask_bits(name).ok_or("a MASK_BITS intrinsic")?;
        let mask = self.mask_register(block, value)?;
        let opcode = match bits {
            8 => KMOVBrk,
            16 => KMOVWrk,
            _ => KMOVQrk,
        };
        self.register_move(block, opcode, mask)
    }

    /// The flags of `kortest` of the mask register of a `MASK_BITS` call's vector, none for any
    /// other value.
    pub(super) fn mask_test_flags(
        &mut self,
        block: BlockId,
        value: ValueId,
    ) -> Result<Option<ValueId>> {
        if !matchers::matches(self.cx, value, &[GenericOp::BuiltinCall]) {
            return Ok(None);
        }
        let call = matchers::defining_op(self.cx, value).expect("a call");
        let Some((_, bits)) =
            matchers::callee_name(self.cx, call).and_then(|name| mask_bits(&name))
        else {
            return Ok(None);
        };
        // The sign bits of a 512-bit mask: `kortest` of its mask register.
        let vector = matchers::call_arguments(self.cx, call)[0];
        let mask = self.mask_register(block, vector)?;
        let opcode = match bits {
            8 => KORTESTBkk,
            16 => KORTESTWkk,
            _ => KORTESTQkk,
        };
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("src1", Input::Now(mask))
                .reg("src2", Input::Now(mask)),
        )?;
        Ok(Some(built.result("eflags")))
    }

    /// A masked load or store under EVEX: `vmovups`/`vmovupd`, for byte and word lanes
    /// `vmovdqu8`/`vmovdqu16`, under the mask register of the mask (`mask_register()`) as write mask, which leaves the memory of inactive lanes alone
    /// and does not fault on it, as `vmaskmov*` of 256 bits; a load zeroes those lanes, or keeps
    /// the pass-through's where it has one that is neither zero nor undefined.
    pub(super) fn masked_memory_evex(
        &mut self,
        block: BlockId,
        call: OperationId,
        address: &AddressMatch,
        (stored, mask, passthru): (Option<ValueId>, ValueId, Option<ValueId>),
        width: u32,
        size: u32,
    ) -> Result<(Selected, Option<ValueId>)> {
        // Store, merging load, zeroing load by lane and register width.
        let (store, merge, zero) = match (width, size.max(128)) {
            (8, 128) => (VMOVDQU8Z128mrk, VMOVDQU8Z128rmk, VMOVDQU8Z128rmkz),
            (8, 256) => (VMOVDQU8Z256mrk, VMOVDQU8Z256rmk, VMOVDQU8Z256rmkz),
            (8, 512) => (VMOVDQU8Zmrk, VMOVDQU8Zrmk, VMOVDQU8Zrmkz),
            (16, 128) => (VMOVDQU16Z128mrk, VMOVDQU16Z128rmk, VMOVDQU16Z128rmkz),
            (16, 256) => (VMOVDQU16Z256mrk, VMOVDQU16Z256rmk, VMOVDQU16Z256rmkz),
            (16, 512) => (VMOVDQU16Zmrk, VMOVDQU16Zrmk, VMOVDQU16Zrmkz),
            (32, 512) => (VMOVUPSZmrk, VMOVUPSZrmk, VMOVUPSZrmkz),
            (64, 512) => (VMOVUPDZmrk, VMOVUPDZrmk, VMOVUPDZrmkz),
            _ => {
                return Err(format!(
                    "no EVEX masked move of {size} bits of {width}-bit lanes"
                ));
            }
        };
        let register = self.mask_register(block, mask)?;
        let state = self.state_input(call);
        if let Some(stored) = stored {
            let builder = MachineBuilder::new(store, block)
                .state(Input::Later(state))
                .reg("mask", Input::Now(register))
                .reg("src", self.vector_input(stored));
            let builder = self.with_address(builder, "dst", address, false)?;
            let built = self.build(builder)?;
            let state = Selected::Value(built.state().expect("a masked move's state"));
            self.map_state(call, state);
            return Ok((state, None));
        }
        let passthru = passthru.expect("a pass-through");
        let zeroed = matchers::is_undef_or_poison(self.cx, passthru)
            || matchers::is_zeroinitializer(self.cx, passthru);
        let opcode = if zeroed { zero } else { merge };
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        if !zeroed {
            builder = builder.reg("src0", self.vector_input(passthru));
        }
        builder = builder.reg("mask", Input::Now(register));
        let builder =
            self.with_address(builder, if zeroed { "src" } else { "src1" }, address, false)?;
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a masked move's state"));
        self.map_state(call, state);
        Ok((state, Some(built.result("dst"))))
    }

    /// A compressing store of `data` at `pointer` as the register form and a store of the lanes it
    /// filled (`X86Policy::compress_through_register`): `pext` of the mask's bits by themselves
    /// gives as many low bits as the mask has active lanes, and the store under those leaves the
    /// memory behind them alone.
    fn compress_then_store(
        &mut self,
        block: BlockId,
        call: OperationId,
        ty: &LlvmType,
        (data, pointer): (ValueId, ValueId),
        mask: ValueId,
    ) -> Result<Selected> {
        let (lanes, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let compress = compress_opcode(ty, "COMPRESS", "rrkz")?;
        let packed = self
            .build(
                MachineBuilder::new(compress, block)
                    .reg("mask", Input::Now(mask))
                    .reg("src1", self.vector_input(data)),
            )?
            .result("dst");
        let (out, into, extract) = match lanes {
            16 => (KMOVWrk, KMOVWkr, PEXT32rr),
            32 => (KMOVDrk, KMOVDkr, PEXT32rr),
            64 => (KMOVQrk, KMOVQkr, PEXT64rr),
            _ => (KMOVBrk, KMOVBkr, PEXT32rr),
        };
        let mut bits = self.register_move(block, out, mask)?;
        if lanes < 8 {
            // The mask register may have bits above the vector's lanes.
            bits = self
                .build(
                    MachineBuilder::new(AND32ri, block)
                        .imm("src2", (1 << lanes) - 1)
                        .reg("src1", Input::Now(bits)),
                )?
                .result("dst");
        }
        let count = self
            .build(
                MachineBuilder::new(extract, block)
                    .reg("src1", Input::Now(bits))
                    .reg("src2", Input::Now(bits)),
            )?
            .result("dst");
        let filled = self.register_move(block, into, count)?;
        let address = self.match_address(pointer, 64, false, true)?;
        let store = match (width, u64::from(width) * lanes) {
            (8, 128) => VMOVDQU8Z128mrk,
            (8, 256) => VMOVDQU8Z256mrk,
            (8, _) => VMOVDQU8Zmrk,
            (16, 128) => VMOVDQU16Z128mrk,
            (16, 256) => VMOVDQU16Z256mrk,
            (16, _) => VMOVDQU16Zmrk,
            (32, 128) => VMOVUPSZ128mrk,
            (32, 256) => VMOVUPSZ256mrk,
            (32, _) => VMOVUPSZmrk,
            (_, 128) => VMOVUPDZ128mrk,
            (_, 256) => VMOVUPDZ256mrk,
            _ => VMOVUPDZmrk,
        };
        let state = self.state_input(call);
        let builder = MachineBuilder::new(store, block)
            .state(Input::Later(state))
            .reg("mask", Input::Now(filled))
            .reg("src", Input::Now(packed));
        let builder = self.with_address(builder, "dst", &address, false)?;
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a masked move's state"));
        self.map_state(call, state);
        Ok(state)
    }

    /// `vpcompress*`/`vpexpand*` or their `ps`/`pd` forms under the mask register of the mask
    /// (`x86/compress_expand.rs`): merging into the pass-through, zeroing where it is zero or
    /// undefined; a compressing store, an expanding load. The state after a memory form, and the
    /// result of one that has one.
    pub(super) fn select_compress_expand(
        &mut self,
        call: OperationId,
        parts: &crate::x86::compress_expand::CompressExpand,
    ) -> Result<(Option<Selected>, Option<ValueId>)> {
        assert!(
            crate::x86::compress_expand::compress_expand_legal(parts, &self.policy.features),
            "a compress or expand without an instruction"
        );
        let block = self.parent(call);
        let register = self.mask_register(block, parts.mask)?;
        if let (Some(pointer), Some(data), false) = (parts.pointer, parts.data, parts.expand)
            && self.policy.compress_through_register
        {
            let state =
                self.compress_then_store(block, call, &parts.ty, (data, pointer), register)?;
            return Ok((Some(state), None));
        }
        let kind = if parts.expand { "EXPAND" } else { "COMPRESS" };
        let memory = parts.pointer.is_some();
        let zeroed = parts.passthru.is_some_and(|passthru| {
            matchers::is_undef_or_poison(self.cx, passthru)
                || matchers::is_zeroinitializer(self.cx, passthru)
        });
        let suffix = if memory && !parts.expand {
            "mrk".to_string()
        } else {
            format!(
                "{}{}",
                if memory { "rm" } else { "rr" },
                if zeroed { "kz" } else { "k" }
            )
        };
        let opcode = compress_opcode(&parts.ty, kind, &suffix)?;
        let mut builder = MachineBuilder::new(opcode, block);
        let address = match parts.pointer {
            Some(pointer) => {
                let address = self.match_address(pointer, 64, false, true)?;
                let state = self.state_input(call);
                builder = builder.state(Input::Later(state));
                Some(address)
            }
            None => None,
        };
        if let Some(passthru) = parts.passthru
            && !zeroed
        {
            builder = builder.reg("src0", self.vector_input(passthru));
        }
        builder = builder.reg("mask", Input::Now(register));
        match &address {
            Some(address) if !parts.expand => {
                let data = parts.data.expect("the stored data");
                builder = builder.reg("src", self.vector_input(data));
                builder = self.with_address(builder, "dst", address, false)?;
            }
            Some(address) => {
                builder = self.with_address(builder, "src1", address, false)?;
            }
            None => {
                let data = parts.data.expect("the data");
                builder = builder.reg("src1", self.vector_input(data));
            }
        }
        let built = self.build(builder)?;
        let mut state = None;
        if memory {
            let selected = Selected::Value(built.state().expect("a memory form's state"));
            self.map_state(call, selected);
            state = Some(selected);
        }
        if !parts.expand && memory {
            return Ok((state, None));
        }
        Ok((state, Some(built.result("dst"))))
    }

    /// The `truncating_store()` intrinsic `name`: `vpmovdb`, `vpmovsdb`, ... of the data
    /// to memory under the mask register of the integer mask, unmasked where the mask is constant
    /// with every lane's bit set, as LLVM. The state after the store (Python's
    /// `select_truncating_store`).
    pub(super) fn select_truncating_store(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<Selected> {
        let (wide, narrow, saturation, size) =
            crate::x86::vector_policy::truncating_store(name).ok_or("a truncating store")?;
        let lanes = size / wide;
        if wide == 16
            && !self
                .policy
                .features
                .contains(crate::x86::features::FeatureBWI)
        {
            return Err(format!("{name} requires the avx512bw target feature"));
        }
        if !self
            .policy
            .features
            .contains(crate::x86::features::FeatureAVX512)
        {
            return Err(format!("{name} requires the avx512f target feature"));
        }
        if size < 512
            && !self
                .policy
                .features
                .contains(crate::x86::features::FeatureVLX)
        {
            return Err(format!("{name} requires the avx512vl target feature"));
        }
        let arguments = matchers::call_arguments(self.cx, call);
        let [pointer, data, mask] = arguments[..] else {
            return Err(format!("Invalid signature for {name}"));
        };
        let function_type = match matchers::call_view(self.cx, call).map(|v| v.function_type) {
            Some(crate::mir::Type::Llvm(text)) => LlvmType::from_mir_text(text),
            _ => return Err(format!("Invalid signature for {name}")),
        };
        let LlvmType::Function {
            parameters,
            variadic,
            ..
        } = function_type
        else {
            return Err(format!("Invalid signature for {name}"));
        };
        let expected = [
            matchers::value_type(self.cx, pointer),
            LlvmType::Vector {
                count: u64::from(lanes),
                scalable: false,
                element: Box::new(LlvmType::Integer(wide)),
            },
            LlvmType::Integer(lanes.max(8)),
        ];
        if variadic || parameters[..] != expected[..] {
            return Err(format!("Invalid signature for {name}"));
        }
        let block = self.parent(call);
        let every = (num_bigint::BigInt::from(1) << lanes) - 1;
        let bits = matchers::int_constant(self.cx, mask);
        let whole = bits.is_some_and(|bits| (bits & &every) == every);
        let letter = |width: u32| match width {
            8 => "B",
            16 => "W",
            32 => "D",
            _ => "Q",
        };
        let opcode_name = format!(
            "VPMOV{saturation}{}{}{}{}",
            letter(wide),
            letter(narrow),
            match size {
                128 => "Z128",
                256 => "Z256",
                _ => "Z",
            },
            if whole { "mr" } else { "mrk" }
        );
        let opcode =
            Opcode::by_name(&opcode_name).ok_or_else(|| format!("no instruction {opcode_name}"))?;
        let register = if whole {
            None
        } else {
            Some(self.integer_mask(block, mask, lanes)?)
        };
        let address = self.match_address(pointer, 64, false, true)?;
        let state = self.state_input(call);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        if let Some(register) = register {
            builder = builder.reg("mask", Input::Now(register));
        }
        builder = builder.reg("src", self.vector_input(data));
        builder = self.with_address(builder, "dst", &address, false)?;
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a store's state"));
        self.map_state(call, state);
        Ok(state)
    }

    /// The mask register with the low `lanes` bits of the integer `mask`: `kmov` from a general
    /// register, `kmovw` for up to 16 lanes, which needs no DQ, the integer's bits above those
    /// lanes left as they come. Scalar legalization has put an i8 or i16 into a 32-bit register
    /// (Python's `_integer_mask`).
    pub(super) fn integer_mask(
        &mut self,
        block: BlockId,
        mask: ValueId,
        lanes: u32,
    ) -> Result<ValueId> {
        let movement = match lanes {
            ..=16 => KMOVWkr,
            32 => KMOVDkr,
            _ => KMOVQkr,
        };
        if let Some(call) = self.classified(mask, lanes) {
            return self.classify_into_mask(call);
        }
        if let Some(bits) = matchers::int_constant(self.cx, mask) {
            let load = if lanes == 64 { MOV64ri } else { MOV32ri };
            let low = bits & &((num_bigint::BigInt::from(1) << lanes) - 1);
            let entry = self.entry;
            let loaded = self
                .build(
                    MachineBuilder::new(load, entry)
                        .imm("src", i128::try_from(low).expect("at most 64 bits")),
                )?
                .result("dst");
            return self.register_move(block, movement, loaded);
        }
        self.register_move(block, movement, mask)
    }

    /// `a` where `mask` is set, else `b`, as `vpblendm*` under the mask register of the compare
    /// of 512-bit vectors that `mask` comes from (`wide_compare_of()`), as LLVM selects such a
    /// select with AVX-512: the compare is one instruction into the mask register, where its
    /// lanes would take another one, and a truncation to the data's lanes one more. None for
    /// another mask.
    pub(super) fn masked_blend(
        &mut self,
        block: BlockId,
        mask: ValueId,
        a: ValueId,
        b: ValueId,
        ty: &LlvmType,
    ) -> Result<Option<ValueId>> {
        let (count, element) = vector_shape(ty).ok_or("not a vector")?;
        let Some(compare) = self.wide_compare_of(mask, count) else {
            return Ok(None);
        };
        let width = element_bits(element)?;
        let bits = super::vectors::vector_bits(ty)?;
        let features = &self.policy.features;
        if (bits < 512 && !features.contains(crate::x86::features::FeatureVLX))
            || (width < 32 && !features.contains(crate::x86::features::FeatureBWI))
        {
            return Ok(None);
        }
        let index = width_index(width)?;
        // A vector of less than 128 bits is in the low lanes of an XMM register.
        let opcode = match bits.max(128) {
            128 => [
                VPBLENDMBZ128rrk,
                VPBLENDMWZ128rrk,
                VPBLENDMDZ128rrk,
                VPBLENDMQZ128rrk,
            ][index],
            256 => [
                VPBLENDMBZ256rrk,
                VPBLENDMWZ256rrk,
                VPBLENDMDZ256rrk,
                VPBLENDMQZ256rrk,
            ][index],
            _ => [VPBLENDMBZrrk, VPBLENDMWZrrk, VPBLENDMDZrrk, VPBLENDMQZrrk][index],
        };
        let register = self.compare_into_mask(compare)?;
        let (b, a) = (self.vector_input(b), self.vector_input(a));
        let built = self.build(
            MachineBuilder::new(opcode, block)
                .reg("mask", Input::Now(register))
                .reg("src1", b)
                .reg("src2", a),
        )?;
        Ok(Some(built.result("dst")))
    }

    /// The vector that `value` is a bitcast of lane by lane, as of floats to integers. One that
    /// regroups the lanes, as of `<8 x i32>` to `<4 x i64>`, has the signs of some of them only.
    pub(super) fn cast_lanes(&self, value: ValueId) -> Option<ValueId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Bitcast]) {
            return None;
        }
        let source = matchers::input_value(self.cx, value, 0);
        let count =
            |value| vector_shape(&matchers::value_type(self.cx, value)).map(|(count, _)| count);
        (count(value).is_some() && count(value) == count(source)).then_some(source)
    }

    /// The compare of 512-bit vectors of `lanes` lanes whose mask `mask` is, sign-extended,
    /// truncated or bitcast lane by lane; none for any other mask.
    fn wide_compare_of(&self, mask: ValueId, lanes: u64) -> Option<OperationId> {
        let mut value = mask;
        for _ in 0..4 {
            if matchers::matches(self.cx, value, &[GenericOp::Sext]) {
                let source = matchers::input_value(self.cx, value, 0);
                let source_type = matchers::value_type(self.cx, source);
                if !matches!(&source_type, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1))
                {
                    value = source;
                    continue;
                }
                let compare = matchers::defining_op(self.cx, source)?;
                if !matches!(
                    GenericOp::from_id(self.cx.opcode(compare)),
                    Some(GenericOp::Icmp | GenericOp::Fcmp)
                ) {
                    return None;
                }
                let operand =
                    matchers::value_type(self.cx, matchers::data_inputs(self.cx, compare)[0]);
                let (count, element) = vector_shape(&operand)?;
                let width = element_bits(element).ok()?;
                return (u64::from(width) * count == 512 && count == lanes).then_some(compare);
            }
            value = if matchers::matches(self.cx, value, &[GenericOp::Trunc]) {
                matchers::input_value(self.cx, value, 0)
            } else {
                self.cast_lanes(value)?
            };
        }
        None
    }
}
