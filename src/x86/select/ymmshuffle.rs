//! Shuffles of 256-bit vectors (Python's `_ymm_shuffle`, `_broadcast`, `_lane_splat`, `_quarter`,
//! `_emit_plan`).
use super::fold::Fold;
use super::vectors::{element_bits, vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::hash::HashMap;
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureAVX2;
use crate::x86::instructions::*;
use crate::x86::registers::{CLS_VR128, CLS_VR256, sub_xmm};
use crate::x86::ymm_shuffle::{Plan, lane_splat, plan_shuffle};
use num_traits::ToPrimitive;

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
            .operation(operation)
            .properties::<OperationProperties>()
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

    /// `opcode` of `operands`, selected already or not, with `immediate` as the operand after
    /// them.
    fn ymm_instruction(
        &mut self,
        block: crate::ir::BlockId,
        opcode: Opcode,
        operands: &[ValueId],
        immediate: Option<i128>,
    ) -> Result<ValueId> {
        let mut builder = MachineBuilder::new(opcode, block);
        for (number, &value) in operands.iter().enumerate() {
            builder = builder.reg(&format!("src{}", number + 1), self.vector_input(value));
        }
        if let Some(immediate) = immediate {
            builder = builder.imm(&format!("src{}", operands.len() + 1), immediate);
        }
        Ok(self.build(builder)?.result("dst"))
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

    /// Lane `lane` of the vector `source` of at most 128 bits in all lanes of a YMM register.
    fn lane_splat_value(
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
        if lane > 0 && width == 64 {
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
        if lane > 0 {
            // The lane at the bottom.
            let outer = self.ymm;
            self.ymm = false;
            let moved = if width == 32 {
                self.vector_unary(block, PSHUFDri, "src1", source, Some(lane as i128 * 0x55))
            } else {
                self.shift_bytes(block, source, lane as u32 * width / 8, false)
            };
            self.ymm = outer;
            low = moved?;
        }
        let opcode = match (width, floating) {
            (8, _) => VPBROADCASTBYrr,
            (16, _) => VPBROADCASTWYrr,
            (32, true) => VBROADCASTSSYrr,
            (32, false) => VPBROADCASTDYrr,
            (64, true) => VBROADCASTSDYrr,
            _ => VPBROADCASTQYrr,
        };
        let input = self.vector_input(low);
        Ok(self
            .build(MachineBuilder::new(opcode, block).reg("src", input))?
            .result("dst"))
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

    /// The instructions of a shuffle `plan` of `inputs`, each step once (`done`).
    fn emit_plan(
        &mut self,
        block: crate::ir::BlockId,
        plan: &Plan,
        inputs: (ValueId, ValueId),
        floating: bool,
        done: &mut HashMap<Plan, ValueId>,
    ) -> Result<ValueId> {
        if let Plan::Source(index) = plan {
            return Ok(if *index == 0 { inputs.0 } else { inputs.1 });
        }
        if let Some(&known) = done.get(plan) {
            return Ok(known);
        }
        let result = match plan {
            Plan::Source(_) => unreachable!(),
            Plan::Halves {
                first,
                second,
                halves,
            } => {
                let first_value = self.emit_plan(block, first, inputs, floating, done)?;
                let all_low = [halves.0, halves.1].iter().all(|h| h.is_none_or(|h| h < 2));
                let second_value = if all_low {
                    first_value
                } else {
                    self.emit_plan(block, second, inputs, floating, done)?
                };
                // Bit 3 of each selector zeroes its half.
                let low = halves.0.map_or(8, |h| h as i128);
                let high = halves.1.map_or(8, |h| h as i128);
                let opcode = if floating {
                    VPERM2F128rri
                } else {
                    VPERM2I128rri
                };
                self.ymm_instruction(
                    block,
                    opcode,
                    &[first_value, second_value],
                    Some(low | high << 4),
                )?
            }
            Plan::Permute {
                source,
                width,
                lanes,
            } => {
                let source_value = self.emit_plan(block, source, inputs, floating, done)?;
                let lanes: Vec<usize> = lanes
                    .iter()
                    .enumerate()
                    .map(|(k, l)| l.unwrap_or(k))
                    .collect();
                if *width == 64 {
                    let opcode = if floating { VPERMPDYri } else { VPERMQYri };
                    let immediate: i128 = lanes
                        .iter()
                        .enumerate()
                        .map(|(k, &l)| ((l & 3) as i128) << (2 * k))
                        .sum();
                    self.ymm_instruction(block, opcode, &[source_value], Some(immediate))?
                } else {
                    let mut words = [0u128; 2];
                    for (k, &lane) in lanes.iter().enumerate() {
                        words[k / 4] |= ((lane & 7) as u128) << (32 * (k % 4));
                    }
                    let indices = self.constant_bits(words[0], words[1], 256)?;
                    let opcode = if floating { VPERMPSYrr } else { VPERMDYrr };
                    self.ymm_instruction(block, opcode, &[indices, source_value], None)?
                }
            }
            Plan::InLane {
                op,
                first,
                second,
                immediate,
                extra,
            } => {
                let first_value = self.emit_plan(block, first, inputs, floating, done)?;
                let second_value = self.emit_plan(block, second, inputs, floating, done)?;
                let big =
                    |n: &num_bigint::BigInt| n.to_i128().ok_or_else(|| "an immediate".to_string());
                match *op {
                    "pshufd" => self.ymm_instruction(
                        block,
                        VPSHUFDYri,
                        &[first_value],
                        Some(big(immediate)?),
                    )?,
                    "pshufb" | "pshufb_or" => {
                        let words = self.u256_words(immediate)?;
                        let constant = self.constant_bits(words.0, words.1, 256)?;
                        let mut result = self.ymm_instruction(
                            block,
                            VPSHUFBYrr,
                            &[first_value, constant],
                            None,
                        )?;
                        if *op == "pshufb_or" {
                            let words = self.u256_words(&extra.0)?;
                            let constant = self.constant_bits(words.0, words.1, 256)?;
                            let other = self.ymm_instruction(
                                block,
                                VPSHUFBYrr,
                                &[second_value, constant],
                                None,
                            )?;
                            result =
                                self.ymm_instruction(block, VPORYrr, &[result, other], None)?;
                        }
                        result
                    }
                    "shuffled_blend" => {
                        let mut shuffled = Vec::new();
                        for (value, imm) in [(first_value, &extra.0), (second_value, &extra.1)] {
                            shuffled.push(self.ymm_instruction(
                                block,
                                VPSHUFDYri,
                                &[value],
                                Some(big(imm)?),
                            )?);
                        }
                        self.ymm_instruction(block, VPBLENDDYrri, &shuffled, Some(big(immediate)?))?
                    }
                    other => {
                        let opcode = match other {
                            "shufpd" => VSHUFPDYrri,
                            "shufps" => VSHUFPSYrri,
                            "punpckldq" => VPUNPCKLDQYrr,
                            "punpckhdq" => VPUNPCKHDQYrr,
                            "palignr" => VPALIGNRYrri,
                            "blend" => VPBLENDDYrri,
                            _ => return Err(format!("unknown in-lane step {other}")),
                        };
                        let imm = if other.starts_with("punpck") {
                            None
                        } else {
                            Some(big(immediate)?)
                        };
                        self.ymm_instruction(block, opcode, &[first_value, second_value], imm)?
                    }
                }
            }
        };
        done.insert(plan.clone(), result);
        Ok(result)
    }

    fn u256_words(&self, number: &num_bigint::BigInt) -> Result<(u128, u128)> {
        let modulus = num_bigint::BigInt::from(1) << 256;
        let wrapped = num_integer::Integer::mod_floor(number, &modulus);
        let low_mask: num_bigint::BigInt = (num_bigint::BigInt::from(1) << 128) - 1;
        let low: num_bigint::BigInt = &wrapped & &low_mask;
        let high: num_bigint::BigInt = &wrapped >> 128;
        let (low, high) = (
            low.to_u128().ok_or("an immediate")?,
            high.to_u128().ok_or("an immediate")?,
        );
        Ok((low, high))
    }

    /// The shuffles of 256-bit vectors that vector legalization lets through.
    pub(super) fn ymm_shuffle(
        &mut self,
        block: crate::ir::BlockId,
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
            if let Some(plan) = plan_shuffle(&mask, width) {
                let floating = matches!(element, LlvmType::Float | LlvmType::Double);
                let result =
                    self.emit_plan(block, &plan, (a, b), floating, &mut HashMap::default())?;
                return Ok(self.selected_or_forward(result));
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
            // The upper half put into the YMM register around the lower one, whose upper bits
            // it replaces.
            let (first, second) = (self.vector_input(a), self.vector_input(b));
            let both = self.build(
                MachineBuilder::new(VINSERTI128rri, block)
                    .reg("src1", first)
                    .imm("src3", 1)
                    .reg("src2", second),
            )?;
            self.read_around_first(both.op);
            return Ok(Selected::Value(both.result("dst")));
        }
        Err(format!("Unsupported 256-bit shuffle {mask:?}"))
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
