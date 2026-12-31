//! Shuffles of 256-bit vectors (Python's `_ymm_shuffle`, `_broadcast`, `_lane_splat`, `_quarter`).
use super::fold::Fold;
use super::vectors::{element_bits, vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::access::owner_of;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureAVX2;
use crate::x86::instructions::*;
use crate::x86::registers::{CLS_VR128, CLS_VR256, sub_xmm};
use crate::x86::shuffle_plan::{lane_splat, plan_shuffle};
use crate::x86::vector_policy::narrowing_permute;

impl Selector<'_> {
    /// Let operand `index` of a 128-bit instruction read the low half of a 256-bit value.
    pub(super) fn low_half(&mut self, operation: OperationId, index: usize) {
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties");
        let mut constraint = ClassConstraint::new(CLS_VR256);
        constraint.subregister = Some(sub_xmm);
        properties.operand_constraints[index] = Some(Type::Class(constraint));
    }

    /// Let the last operand of `operation`, of class `x.vr256`, read an XMM value as the YMM
    /// register around it, where the instruction never reads the upper half.
    pub(super) fn read_around(&mut self, operation: OperationId) {
        let last = self
            .cx
            .properties::<OperationProperties>(operation)
            .expect("MIR properties")
            .operand_constraints
            .len()
            - 1;
        self.read_around_operand(operation, last);
    }

    /// Let operand `index` of `operation`, of class `x.vr256`, read an XMM value as the YMM
    /// register around it.
    pub(super) fn read_around_operand(&mut self, operation: OperationId, index: usize) {
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties");
        let mut constraint = ClassConstraint::new(CLS_VR128);
        constraint.outer = Some(CLS_VR256);
        properties.operand_constraints[index] = Some(Type::Class(constraint));
    }

    /// The ZMM form of a `broadcast_memory_opcode`.
    fn zmm_broadcast_memory_opcode(width: u32, floating: bool) -> Result<Opcode> {
        Ok(match (width, floating) {
            (8, _) => VPBROADCASTBZrm,
            (16, _) => VPBROADCASTWZrm,
            (32, true) => VBROADCASTSSZrm,
            (32, false) => VPBROADCASTDZrm,
            (64, true) => VBROADCASTSDZrm,
            (64, false) => VPBROADCASTQZrm,
            _ => return Err("a broadcast width".into()),
        })
    }

    fn broadcast_memory_opcode(width: u32, floating: bool) -> Result<Opcode> {
        Ok(match (width, floating) {
            (8, _) => VPBROADCASTBYrm,
            (16, _) => VPBROADCASTWYrm,
            (32, true) => VBROADCASTSSYrm,
            (32, false) => VPBROADCASTDYrm,
            (64, true) => VBROADCASTSDYrm,
            (64, false) => VPBROADCASTQYrm,
            _ => return Err("a broadcast width".into()),
        })
    }

    /// The scalar that `insert` puts into lane 0, in every lane of a YMM register.
    pub(super) fn broadcast(
        &mut self,
        block: crate::ir::BlockId,
        insert: ValueId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let scalar = matchers::input_value(self.cx, insert, 1);
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        if let Some((load, address)) = self.match_load_address_operand(scalar, &Fold::default())? {
            // Broadcast straight from memory.
            let opcode = Self::broadcast_memory_opcode(width, floating)?;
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
            return self.register_move(
                block,
                if width == 32 {
                    VBROADCASTSSYrr
                } else {
                    VBROADCASTSDYrr
                },
                scalar,
            );
        }
        let low = self.register_move(
            block,
            if width == 64 {
                MOV64toPQIrr
            } else {
                MOVDI2PDIrr
            },
            scalar,
        )?;
        let opcode = match width {
            8 => VPBROADCASTBYrr,
            16 => VPBROADCASTWYrr,
            32 => VPBROADCASTDYrr,
            _ => VPBROADCASTQYrr,
        };
        self.register_move(block, opcode, low)
    }

    /// Lane `lane` of the vector `source` of at most 128 bits, for a ZMM register at most 256, in
    /// all lanes of a YMM or ZMM register: `vbroadcastss`, `vpbroadcastd` and the others from the
    /// XMM register, or from the lane's bytes in memory where `source` is a load only this reads.
    /// Another lane than 0 moves down by `vpshufd`, or `vpsrldq` for other widths, first, after
    /// `vextracti128 $1` from the upper half; qword lane 1 for a YMM register is one
    /// `vpermq`/`vpermpd` of the XMM register read as YMM, as in LLVM.
    pub(super) fn lane_splat_value(
        &mut self,
        block: crate::ir::BlockId,
        source: ValueId,
        lane: usize,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        let mut matched = self.match_load_address_operand(source, &Fold::default())?;
        if lane > 0
            && let Some((load, address)) = matched.take()
        {
            let offset = (lane as u32 * width / 8) as i64;
            matched = self.displaced(&address, offset).map(|moved| (load, moved));
        }
        if let Some((load, address)) = matched {
            let opcode = if self.zmm {
                Self::zmm_broadcast_memory_opcode(width, floating)?
            } else {
                Self::broadcast_memory_opcode(width, floating)?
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
        if lane > 0 && width == 64 && !self.zmm {
            let opcode = if floating { VPERMPDYri } else { VPERMQYri };
            let input = self.vector_input(source);
            let built = self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", input)
                    .imm("src2", 0x55),
            )?;
            self.read_around(built.op);
            return Ok(built.result("dst"));
        }
        let mut low = source;
        let mut lane = lane;
        // A YMM source, of which the next instruction reads the lower half.
        let mut whole = vector_bits(ty)? == 256;
        if whole && lane as u32 * width >= 128 {
            low = self.extract_half(block, source, true)?;
            lane -= (128 / width) as usize;
            whole = false;
        }
        if lane > 0 {
            // The lane at the bottom.
            let outer = (self.ymm, self.zmm);
            (self.ymm, self.zmm) = (false, false);
            let moved = if width == 32 {
                self.vector_unary(block, PSHUFDri, low, Some(lane as i128 * 0x55))
            } else {
                self.shift_bytes(block, low, lane as u32 * width / 8, false)
            };
            (self.ymm, self.zmm) = outer;
            low = moved?;
            if whole {
                let shuffle = owner_of(self.cx, low).expect("the shuffle");
                self.low_half(shuffle, 0);
                whole = false;
            }
        }
        let opcode = match (width, floating, self.zmm) {
            (8, _, false) => VPBROADCASTBYrr,
            (8, _, true) => VPBROADCASTBZrr,
            (16, _, false) => VPBROADCASTWYrr,
            (16, _, true) => VPBROADCASTWZrr,
            (32, true, false) => VBROADCASTSSYrr,
            (32, true, true) => VBROADCASTSSZrr,
            (32, false, false) => VPBROADCASTDYrr,
            (32, false, true) => VPBROADCASTDZrr,
            (64, true, false) => VBROADCASTSDYrr,
            (64, true, true) => VBROADCASTSDZrr,
            (_, _, false) => VPBROADCASTQYrr,
            (_, _, true) => VPBROADCASTQZrr,
        };
        let input = self.vector_input(low);
        let built = self.build(MachineBuilder::new(opcode, block).reg("src", input))?;
        if whole {
            self.low_half(built.op, 0);
        }
        Ok(built.result("dst"))
    }

    /// `address` `offset` bytes further on, or none where the displacement no longer fits its 32
    /// bits.
    fn displaced(
        &self,
        address: &super::address::AddressMatch,
        offset: i64,
    ) -> Option<super::address::AddressMatch> {
        let mut moved = address.clone();
        let constant = moved
            .address
            .get_or_insert(crate::x86::operands::ConstantAddress {
                offset: 0,
                relocation: crate::x86::operands::Relocation::Absolute,
                target: crate::x86::operands::AddressTarget::None,
            });
        let displacement = constant.offset + offset;
        if !(-(1i64 << 31)..1i64 << 31).contains(&displacement) {
            return None;
        }
        constant.offset = displacement;
        Some(moved)
    }

    /// The bytes of the 256-bit `value` from `offset` on, within one half, at the bottom of an
    /// XMM register (vextracti128, then vpsrldq). The lower half is shifted in place.
    fn quarter(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        offset: u32,
    ) -> Result<ValueId> {
        if offset == 0 {
            return self.extract_half(block, value, false);
        }
        let mut value = value;
        let mut offset = offset;
        let upper = offset >= 16;
        if upper {
            value = self.extract_half(block, value, true)?;
            offset -= 16;
            if offset == 0 {
                return Ok(value);
            }
        }
        // The VEX form, untied, as reading part of a YMM register needs.
        let input = self.vector_input(value);
        let shift = self.build(
            MachineBuilder::new(VPSRLDQri, block)
                .reg("src1", input)
                .imm("src2", i128::from(offset)),
        )?;
        if !upper {
            self.low_half(shift.op, 0);
        }
        Ok(shift.result("dst"))
    }

    /// The shuffles of 256-bit vectors that vector legalization lets through.
    pub(super) fn ymm_shuffle(
        &mut self,
        block: crate::ir::BlockId,
        instruction: OperationId,
        a: ValueId,
        b: ValueId,
        mask: &[Option<usize>],
    ) -> Result<Selected> {
        let ty = matchers::value_type(self.cx, a);
        let (lanes, element) = vector_shape(&ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let lanes = lanes as usize;
        let defined: Vec<(usize, usize)> = mask
            .iter()
            .enumerate()
            .filter_map(|(i, l)| l.map(|l| (i, l)))
            .collect();
        if defined.iter().all(|&(_, lane)| lane == 0)
            && matchers::matches(self.cx, a, &[GenericOp::InsertElement])
            && matchers::int_constant(self.cx, matchers::input_value(self.cx, a, 2))
                .is_some_and(|c| *c == num_bigint::BigInt::from(0))
        {
            return Ok(Selected::Value(self.broadcast(block, a, &ty)?));
        }
        let source_bits = vector_bits(&ty)?;
        let result_bits = width as usize * mask.len();
        if result_bits == 256
            && let Some(lane) = lane_splat(mask, width, lanes as u64)
        {
            return Ok(Selected::Value(self.lane_splat_value(block, a, lane, &ty)?));
        }
        let widened = if b == a || self.undefined_vector(b, 4).is_some() {
            self.widened(a)
        } else {
            None
        };
        if result_bits == 256
            && let Some((narrow_value, _)) = widened
        {
            // A lane of the lower half of a widened vector in all lanes, as a splat of that
            // 128-bit vector.
            let narrow = matchers::value_type(self.cx, narrow_value);
            let (narrow_lanes, _) = vector_shape(&narrow).ok_or("not a vector")?;
            let reads: Vec<Option<usize>> = mask
                .iter()
                .map(|lane| match lane {
                    Some(l) if !(*l >= lanes && b != a) => Some(l % lanes),
                    _ => None,
                })
                .collect();
            if let Some(lane) = lane_splat(&reads, width, narrow_lanes) {
                return Ok(Selected::Value(self.lane_splat_value(
                    block,
                    narrow_value,
                    lane,
                    &narrow,
                )?));
            }
        }
        if source_bits == 256 && result_bits == 256 {
            // Lanes of an undefined input are undefined.
            let mask: Vec<Option<usize>> = mask
                .iter()
                .map(|lane| {
                    lane.and_then(|l| {
                        let source = if l / lanes == 0 { a } else { b };
                        if matchers::is_undef_or_poison(self.cx, source) {
                            None
                        } else {
                            Some(l)
                        }
                    })
                })
                .collect();
            if let Some(plan) = plan_shuffle(&mask, width, &self.policy.features) {
                return self.emit_shuffle(block, instruction, &plan, [a, b]);
            }
        }
        if source_bits == 256 && result_bits == 128 && !defined.is_empty() {
            let start = defined[0].1 as i64 - defined[0].0 as i64;
            if (start == 0 || start == (lanes / 2) as i64)
                && defined
                    .iter()
                    .all(|&(i, lane)| lane as i64 == start + i as i64)
            {
                // vextracti128: the upper half, or a copy of the lower one.
                return Ok(Selected::Value(self.extract_half(block, a, start != 0)?));
            }
        }
        if source_bits == 256
            && result_bits <= 128
            && narrowing_permute(
                &matchers::value_type(self.cx, self.cx.operation(instruction).results()[0]),
                &ty,
                &self.policy.features,
            )
        {
            // A permute of the YMM registers whose low half is the result, which x86_combine
            // reads in place (`vextracti128 $0`).
            let mut padded: Vec<Option<usize>> = mask
                .iter()
                .map(|lane| {
                    lane.filter(|&l| {
                        !matchers::is_undef_or_poison(self.cx, if l < lanes { a } else { b })
                    })
                })
                .collect();
            padded.resize(lanes, None);
            if let Some(plan) = plan_shuffle(&padded, width, &self.policy.features) {
                let wide = match self.emit_shuffle(block, instruction, &plan, [a, b])? {
                    Selected::Value(value) | Selected::Forward(value) => value,
                    Selected::Nothing => unreachable!("a shuffle has a value"),
                };
                return Ok(Selected::Value(self.extract_half(block, wide, false)?));
            }
        }
        if source_bits == 256 && matches!(result_bits, 32 | 64) && !defined.is_empty() {
            let start = defined[0].1 as i64 - defined[0].0 as i64;
            let half = (lanes / 2) as i64;
            if start >= 0
                && defined
                    .iter()
                    .all(|&(i, lane)| lane as i64 == start + i as i64)
                && start / half == (start + mask.len() as i64 - 1) / half
            {
                return Ok(Selected::Value(self.quarter(
                    block,
                    a,
                    (start as u32) * width / 8,
                )?));
            }
        }
        if source_bits == 128 && result_bits == 256 && defined.iter().all(|&(i, lane)| lane == i) {
            // Two narrowed YMM vectors concatenate as one two-input pack.
            let (left, right) = (self.packed_truncation(a)?, self.packed_truncation(b)?);
            if let (Some((left_source, left_pack)), Some((right_source, right_pack))) =
                (left, right)
                && left_pack == right_pack
                && self.policy.features.contains(FeatureAVX2)
                && vector_bits(&matchers::value_type(self.cx, left_source))? == 256
                && vector_bits(&matchers::value_type(self.cx, right_source))? == 256
            {
                let packed = self.vector_binary(block, left_pack, left_source, right_source)?;
                let input = self.vector_input(packed);
                let ordered = self.build(
                    MachineBuilder::new(VPERMQYri, block)
                        .reg("src1", input)
                        .imm("src2", 0xD8),
                )?;
                return Ok(Selected::Value(ordered.result("dst")));
            }
            return Ok(Selected::Value(self.join_halves(block, a, b)?));
        }
        self.shuffle_by_bytes(block, a, b, mask)
    }

    fn join_halves(
        &mut self,
        block: crate::ir::BlockId,
        a: ValueId,
        b: ValueId,
    ) -> Result<ValueId> {
        // The upper half put into the YMM register around the lower one, whose upper bits
        // it replaces.
        let (first, second) = (self.vector_input(a), self.vector_input(b));
        let both = self.build(
            MachineBuilder::new(self.insert_half(), block)
                .reg("src1", first)
                .imm("src3", 1)
                .reg("src2", second),
        )?;
        self.read_around_first(both.op);
        Ok(both.result("dst"))
    }

    /// Form each 128-bit part with one pshufb per contributing source part,
    /// in first-use order. Each leaves zeros for the others to OR into.
    pub(super) fn shuffle_by_bytes(
        &mut self,
        block: crate::ir::BlockId,
        a: ValueId,
        b: ValueId,
        mask: &[Option<usize>],
    ) -> Result<Selected> {
        let ty = matchers::value_type(self.cx, a);
        let (count, element) = vector_shape(&ty).ok_or("not a vector")?;
        let count = count as usize;
        let size = element_bits(element)? as usize / 8;
        let per_part = 16 / size;
        let bits = vector_bits(&ty)?;
        let outer = (self.ymm, self.zmm);
        (self.ymm, self.zmm) = (false, false);
        let result = (|| {
            let mut taken = crate::hash::HashMap::default();
            let mut results = Vec::new();
            for chunk in mask.chunks(per_part) {
                let mut controls: Vec<((usize, usize), [u8; 16])> = Vec::new();
                for (place, &pick) in chunk.iter().enumerate() {
                    let Some(lane) = pick else { continue };
                    let source = (lane / count, lane % count / per_part);
                    if matchers::is_undef_or_poison(self.cx, [a, b][source.0]) {
                        continue;
                    }
                    let index = controls
                        .iter()
                        .position(|(s, _)| *s == source)
                        .unwrap_or_else(|| {
                            controls.push((source, [0x80; 16]));
                            controls.len() - 1
                        });
                    let first = lane % count % per_part * size;
                    for byte in 0..size {
                        controls[index].1[place * size + byte] = (first + byte) as u8;
                    }
                }
                let mut part = None;
                for (source, control) in controls {
                    let value = if let Some(&value) = taken.get(&source) {
                        value
                    } else {
                        let input = [a, b][source.0];
                        let value = match bits {
                            512 => self.extract_quarter(block, input, source.1 as u64)?,
                            256 => self.extract_half(block, input, source.1 != 0)?,
                            _ => input,
                        };
                        taken.insert(source, value);
                        value
                    };
                    let mask = self.constant_bits(u128::from_le_bytes(control), 0, 128)?;
                    let moved = self.vector_binary(block, PSHUFBrr, value, mask)?;
                    part = Some(match part {
                        None => moved,
                        Some(old) => self.vector_binary(block, PORrr, old, moved)?,
                    });
                }
                results.push(match part {
                    Some(p) => p,
                    None => self.constant_bits(0, 0, 128)?,
                });
            }
            let value = match results[..] {
                [one] => one,
                [lo, hi] => self.join_halves(block, lo, hi)?,
                [a, b, c, d] => {
                    let lo = self.join_halves(block, a, b)?;
                    let hi = self.join_halves(block, c, d)?;
                    self.join_zmm_halves(block, lo, hi)?
                }
                _ => return Err("unexpected shuffle width".into()),
            };
            Ok(Selected::Value(value))
        })();
        (self.ymm, self.zmm) = outer;
        result
    }

    /// Let operand 0 of the instruction read an XMM value as the YMM register around it.
    fn read_around_first(&mut self, operation: OperationId) {
        let properties = self
            .cx
            .properties_mut::<OperationProperties>(operation)
            .expect("MIR properties");
        let mut constraint = ClassConstraint::new(CLS_VR128);
        constraint.outer = Some(CLS_VR256);
        properties.operand_constraints[0] = Some(Type::Class(constraint));
    }
}
