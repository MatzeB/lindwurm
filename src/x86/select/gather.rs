//! `g.gather` as an AVX2 gather (Python's `_isel_gather.py`).
//!
//! The form follows from the lanes' and the index's width; the `Y` form where the data or the
//! index takes a YMM register. A form gathers a fixed number of lanes, and a gather of fewer has
//! the mask clear in the others, which the instruction then neither loads nor faults on.
use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, GenericProps, LlvmType};
use crate::x86::builder::{Address, Input, MachineBuilder};
use crate::x86::features::FeatureAVX2;
use crate::x86::instructions::*;
use crate::x86::operands::{AddressTarget, ConstantAddress, Relocation};
use num_traits::ToPrimitive;

fn gather_lanes(lane_bits: u32, index_bits: u32, ymm: bool) -> u32 {
    (if ymm { 256 } else { 128 }) / lane_bits.max(index_bits)
}

fn vector_of(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

fn data_bits(lane_bits: u32, index_bits: u32, ymm: bool) -> u32 {
    if ymm {
        gather_lanes(lane_bits, index_bits, ymm) * lane_bits
    } else {
        128
    }
}

impl Selector<'_> {
    /// The compare of qword or double lanes whose mask `value` is, truncated to dwords after a
    /// sign extension to qwords (Python's `_qword_compare_half`).
    fn qword_compare_half(&self, value: ValueId) -> Option<OperationId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Trunc]) {
            return None;
        }
        let extended = matchers::input_value(self.cx, value, 0);
        if matchers::value_type(self.cx, extended) != vector_of(LlvmType::Integer(64), 8)
            || !matchers::matches(self.cx, extended, &[GenericOp::Sext])
        {
            return None;
        }
        let mask = matchers::input_value(self.cx, extended, 0);
        if !matchers::matches(self.cx, mask, &[GenericOp::Icmp, GenericOp::Fcmp]) {
            return None;
        }
        let compare = matchers::defining_op(self.cx, mask)?;
        let LlvmType::Vector { element, .. } =
            matchers::value_type(self.cx, matchers::input_value(self.cx, mask, 0))
        else {
            return None;
        };
        if !matches!(*element, LlvmType::Integer(64) | LlvmType::Double) {
            return None;
        }
        Some(compare)
    }

    /// Concatenate two eight-lane compare masks in the opmask registers (Python's
    /// `_joined_compare_mask`).
    fn joined_compare_mask(
        &mut self,
        block: BlockId,
        gather: OperationId,
        mask: ValueId,
    ) -> Result<Option<ValueId>> {
        if matchers::value_type(self.cx, mask) != vector_of(LlvmType::Integer(32), 16)
            || !matchers::matches(self.cx, mask, &[GenericOp::ShuffleVector])
        {
            return Ok(None);
        }
        // The other memory reader already packs this mask. Share that result and let allocation
        // copy it for the gather's destructive operand.
        let shared = self.cx.value(mask).uses().iter().any(|&use_| {
            let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
                return false;
            };
            user != gather
                && (matches!(
                    GenericOp::from_id(self.cx.opcode(user)),
                    Some(GenericOp::Gather | GenericOp::Scatter)
                ) || crate::isel::masked_memory::masked_kind_in(self.cx, user).is_some())
        });
        if shared {
            return Ok(None);
        }
        let inputs = matchers::data_inputs(
            self.cx,
            matchers::defining_op(self.cx, mask).expect("a shuffle"),
        );
        let (low, high) = (inputs[0], inputs[1]);
        if matchers::value_type(self.cx, low) != vector_of(LlvmType::Integer(32), 8) {
            return Ok(None);
        }
        let in_order = matchers::vector_mask(self.cx, mask)
            .is_some_and(|order| order.iter().enumerate().all(|(i, &lane)| lane == Some(i)));
        if !in_order {
            return Ok(None);
        }
        let (Some(low_compare), Some(high_compare)) =
            (self.qword_compare_half(low), self.qword_compare_half(high))
        else {
            return Ok(None);
        };
        let lo = self.compare_into_mask(low_compare)?;
        let hi = self.compare_into_mask(high_compare)?;
        let joined = self.build(
            MachineBuilder::new(KUNPCKBWkk, block)
                .reg("src1", Input::Now(hi))
                .reg("src2", Input::Now(lo)),
        )?;
        Ok(Some(joined.result("dst")))
    }

    /// Which lanes a constant mask loads: true `i1` lanes, integer lanes with the sign bit set;
    /// none for a variable mask.
    fn mask_lanes(&self, mask: ValueId, lanes: usize) -> Option<Vec<bool>> {
        if matchers::is_zeroinitializer(self.cx, mask) {
            return Some(vec![false; lanes]);
        }
        if !matchers::matches(self.cx, mask, &[GenericOp::Constant]) {
            return None;
        }
        let LlvmType::Vector { element, .. } = matchers::value_type(self.cx, mask) else {
            return None;
        };
        let LlvmType::Integer(bits) = *element else {
            return None;
        };
        let found = matchers::int_lanes(self.cx, mask)?;
        Some(
            found
                .iter()
                .map(|l| match l {
                    matchers::IntLane::Value(v) => {
                        if bits == 1 {
                            *v != 0
                        } else {
                            *v >> (bits - 1) & 1 == 1
                        }
                    }
                    _ => false,
                })
                .collect(),
        )
    }

    /// `(x, c)` where every lane of `value` is that of `x` plus c, so that c can move into the
    /// displacement: always for qword lanes, for dword lanes only where the add does not wrap.
    fn splat_addend(&self, value: ValueId, lane_bits: u32) -> Option<(ValueId, i128)> {
        if !matchers::matches(self.cx, value, &[GenericOp::Add]) {
            return None;
        }
        let add = matchers::defining_op(self.cx, value)?;
        if lane_bits == 32 {
            let nsw = crate::mir::generic::Flags::keyword_bit("nsw")?;
            let flagged = matches!(matchers::generic(self.cx, add), GenericProps::BinOp(b) if b.flags.contains(nsw));
            if !flagged {
                return None;
            }
        }
        let parts = matchers::data_inputs(self.cx, add);
        for (x, c) in [(parts[0], parts[1]), (parts[1], parts[0])] {
            if !matchers::matches(self.cx, c, &[GenericOp::Constant])
                || matchers::is_zeroinitializer(self.cx, c)
            {
                continue;
            }
            let width = match matchers::value_type(self.cx, c) {
                LlvmType::Vector { element, .. } => match *element {
                    LlvmType::Integer(bits) => bits,
                    _ => continue,
                },
                _ => continue,
            };
            let Some(lanes) = matchers::int_lanes(self.cx, c) else {
                continue;
            };
            let mut distinct = lanes.clone();
            distinct.dedup();
            if let [matchers::IntLane::Value(v)] = distinct.as_slice() {
                let signed = if *v >> (width - 1) & 1 == 1 {
                    *v as i128 - (1i128 << width)
                } else {
                    *v as i128
                };
                return Some((x, signed));
            }
        }
        None
    }

    /// The base register and displacement of the gather's scalar base: none for a null base.
    fn gather_base(&mut self, base: ValueId) -> Result<Option<super::address::AddressMatch>> {
        use super::address::AddressMatch;
        let mut base = base;
        let mut offset = 0i64;
        while matchers::matches(self.cx, base, &[GenericOp::PtrAdd]) {
            let add = matchers::defining_op(self.cx, base).expect("a ptr_add");
            let parts = matchers::data_inputs(self.cx, add);
            let Some(constant) = matchers::int_constant(self.cx, parts[1]).and_then(|c| c.to_i64())
            else {
                break;
            };
            base = parts[0];
            offset += constant;
        }
        let null = matchers::int_constant(self.cx, base).is_some_and(|c| *c == num_bigint::BigInt::from(0))
            || (matchers::matches(self.cx, base, &[GenericOp::Constant]) && matchers::is_zeroinitializer(self.cx, base))
            || matchers::source(self.cx, base).is_some_and(|s| {
                matches!(s.attributes.get("constant"), Some(crate::mir::DataValue::String(t)) if t.ends_with(" null"))
            });
        if null {
            if offset == 0 {
                return Ok(None);
            }
            return Ok(Some(AddressMatch {
                address: Some(ConstantAddress::offset(offset)),
                base: None,
                index: None,
                scale: 0,
                segment: None,
            }));
        }
        let found = self.match_address(base, 64, false, true)?;
        let plain = found.address.as_ref().is_none_or(|a| {
            a.target == AddressTarget::None && a.relocation == Relocation::Absolute
        });
        if found.index.is_none() && found.segment.is_none() && found.base.is_some() && plain {
            offset += found.address.as_ref().map_or(0, |a| a.offset);
            return Ok(Some(AddressMatch {
                address: Some(ConstantAddress::offset(offset)),
                base: found.base,
                index: None,
                scale: 0,
                segment: None,
            }));
        }
        Ok(Some(AddressMatch {
            address: Some(ConstantAddress::offset(offset)),
            base: Some(base),
            index: None,
            scale: 0,
            segment: None,
        }))
    }

    fn gather_copy(
        &mut self,
        block: crate::ir::BlockId,
        value: ValueId,
        bits: u32,
    ) -> Result<ValueId> {
        let opcode = match bits {
            512 => VMOVAPSZrr,
            256 => VMOVAPSYrr,
            _ => MOVAPSrr,
        };
        self.register_move(block, opcode, value)
    }

    /// The VSIB address of an indexed access (Python's `_indexed_address`): its base register,
    /// if any, and its displacement, with the base and the packed indices left empty for
    /// [`Self::fill_indexed_address`] to set or enqueue last, as Python does.
    fn indexed_address(
        &mut self,
        base: ValueId,
        scale: i64,
        mut displacement: i64,
    ) -> Result<(Address, Option<ValueId>)> {
        let mut base_match = self.gather_base(base)?;
        if let Some(found) = base_match.clone() {
            let offset = found.address.as_ref().map_or(0, |a| a.offset);
            if (-(1i64 << 31)..1i64 << 31).contains(&(displacement + offset)) {
                displacement += offset;
            } else {
                base_match = Some(super::address::AddressMatch {
                    address: None,
                    base: Some(base),
                    index: None,
                    scale: 0,
                    segment: None,
                });
            }
        }
        let base_register = base_match.and_then(|m| m.base);
        let address = Address {
            constant: (displacement != 0).then(|| ConstantAddress::offset(displacement)),
            base: base_register.map(|_| Input::Empty),
            index: Some(Input::Empty),
            scale: (scale as u32).trailing_zeros() as u8,
            segment: None,
        };
        Ok((address, base_register))
    }

    /// Set or enqueue the base, then the index, of an address of [`Self::indexed_address`] in
    /// its empty operands.
    fn fill_indexed_address(
        &mut self,
        empty: &[crate::ir::OperandId],
        base_register: Option<ValueId>,
        index: ValueId,
    ) {
        let mut next = 0;
        if let Some(register) = base_register {
            self.set_or_enqueue(empty[next], register);
            next += 1;
        }
        self.set_or_enqueue(empty[next], index);
    }

    /// The state of a constant-mask `g.scatter`: `vpscatterq*` under a fresh mask register, which
    /// the instruction clears.
    pub(super) fn select_scatter(&mut self, scatter: OperationId) -> Result<Selected> {
        let inputs = matchers::data_inputs(self.cx, scatter);
        let (base, index, source) = (inputs[0], inputs[1], inputs[2]);
        let LlvmType::Vector {
            count: lanes,
            element,
            ..
        } = matchers::value_type(self.cx, source)
        else {
            return Err("a scatter of a non-vector".into());
        };
        let bits = match *element {
            LlvmType::Float => 32,
            LlvmType::Double | LlvmType::Pointer { .. } => 64,
            LlvmType::Integer(bits) => bits,
            ref other => return Err(format!("Unsupported scatter element {other:?}")),
        };
        let opcode = match (lanes, bits) {
            (2, 32) => VPSCATTERQDZ128mr,
            (4, 32) => VPSCATTERQDZ256mr,
            (8, 32) => VPSCATTERQDZmr,
            (2, 64) => VPSCATTERQQZ128mr,
            (4, 64) => VPSCATTERQQZ256mr,
            (8, 64) => VPSCATTERQQZmr,
            _ => return Err(format!("no scatter of {lanes} lanes of {bits} bits")),
        };
        let block = self.parent(scatter);
        let GenericProps::Scatter(props) = matchers::generic(self.cx, scatter).clone() else {
            return Err("a scatter without its record".into());
        };
        let mask = if props.mask == (1i64 << lanes) - 1 {
            self.build(MachineBuilder::new(KSET1W, block))?
                .result("dst")
        } else {
            let constant = self.int_constant(&props.mask.into(), 32)?;
            self.register_move(block, KMOVWkr, constant)?
        };
        let state_input = self.state_input(scatter);
        let (address, base_register) = self.indexed_address(base, props.scale, 0)?;
        let builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .reg("mask", Input::Now(mask))
            .reg("src", Input::Empty)
            .address("dst", address);
        let built = self.build(builder)?;
        self.set_or_enqueue(built.empty[0], source);
        self.fill_indexed_address(&built.empty[1..], base_register, index);
        let state = Selected::Value(built.state().expect("a scatter's state"));
        self.map_state(scatter, state);
        Ok(state)
    }

    /// `vscatter*` of the intrinsic `call` (`x86/scatter_intrinsics.rs`) under the mask register of
    /// its integer mask. The state after it.
    pub(super) fn select_scatter_intrinsic(
        &mut self,
        call: OperationId,
        shape: &crate::x86::scatter_intrinsics::ScatterIntrinsic,
    ) -> Result<Selected> {
        let arguments = matchers::call_arguments(self.cx, call);
        let [base, mask, index, source, scale] = arguments[..] else {
            return Err("a scatter's arguments".into());
        };
        let scale = matchers::int_constant(self.cx, scale)
            .and_then(num_traits::ToPrimitive::to_i64)
            .ok_or("a scatter's scale")?;
        let block = self.parent(call);
        let mask = self.mask_register(block, mask)?;
        let state_input = self.state_input(call);
        let (address, base_register) = self.indexed_address(base, scale, 0)?;
        let builder = MachineBuilder::new(shape.op, block)
            .state(Input::Later(state_input))
            .reg("mask", Input::Now(mask))
            .reg("src", Input::Empty)
            .address("dst", address);
        let built = self.build(builder)?;
        self.set_or_enqueue(built.empty[0], source);
        self.fill_indexed_address(&built.empty[1..], base_register, index);
        let state = Selected::Value(built.state().expect("a scatter's state"));
        self.map_state(call, state);
        Ok(state)
    }

    /// The state and value of `gather`.
    pub(super) fn select_gather(&mut self, gather: OperationId) -> Result<(Selected, ValueId)> {
        let result = matchers::result_value(self.cx, gather);
        if let (Some(&state), Some(&value)) =
            (self.state_map.get(&gather), self.value_map.get(&result))
        {
            return Ok((state, value));
        }
        if !self.policy.features.contains(FeatureAVX2) {
            return Err("Gathers need AVX2".into());
        }
        let inputs = matchers::data_inputs(self.cx, gather);
        let (base, mut index, mask, passthru) = (inputs[0], inputs[1], inputs[2], inputs[3]);
        let ty = matchers::value_type(self.cx, result);
        let index_type = matchers::value_type(self.cx, index);
        let (
            LlvmType::Vector {
                count: lanes,
                element,
                ..
            },
            LlvmType::Vector {
                element: index_element,
                ..
            },
        ) = (&ty, &index_type)
        else {
            return Err("a gather of non-vectors".into());
        };
        let lanes = *lanes as usize;
        let (lane_bits, floating) = match &**element {
            LlvmType::Float => (32, true),
            LlvmType::Double => (64, true),
            LlvmType::Integer(bits) => (*bits, false),
            LlvmType::Pointer { .. } => (64, false),
            other => return Err(format!("Unsupported gather element {other:?}")),
        };
        let LlvmType::Integer(index_bits) = **index_element else {
            return Err("a gather with non-integer indices".into());
        };
        let (opcode, width, bits) = if self.zmm {
            if !gather_zmm_legal(self.cx, gather, &self.policy.features) {
                return Err("a ZMM gather that is not legal".into());
            }
            let opcode = match (lane_bits, floating, index_bits) {
                (64, true, 32) => VGATHERDPDZrm,
                (64, true, 64) => VGATHERQPDZrm,
                (32, true, 32) => VGATHERDPSZrm,
                (32, true, 64) => VGATHERQPSZrm,
                (64, false, 32) => VPGATHERDQZrm,
                (64, false, 64) => VPGATHERQQZrm,
                (32, false, 64) => VPGATHERQDZrm,
                (32, false, 32) => VPGATHERDDZrm,
                _ => return Err("no ZMM gather form".into()),
            };
            let width = 512 / lane_bits.max(index_bits);
            if lanes as u32 != width {
                return Err("a ZMM gather of other than full width".into());
            }
            (opcode, width, width * lane_bits)
        } else {
            let ymm = lanes as u32 > gather_lanes(lane_bits, index_bits, false);
            (
                gather_form(lane_bits, floating, index_bits == 32, ymm),
                gather_lanes(lane_bits, index_bits, ymm),
                data_bits(lane_bits, index_bits, ymm),
            )
        };
        let active = self.mask_lanes(mask, lanes);
        let GenericProps::Gather(props) = matchers::generic(self.cx, gather).clone() else {
            return Err("a gather without its record".into());
        };
        let scale = props.scale;
        if !matches!(scale, 1 | 2 | 4 | 8) {
            return Err("a gather scale".into());
        }
        let mut displacement = 0i64;
        while let Some((peeled, constant)) = self.splat_addend(index, index_bits) {
            let moved = displacement as i128 + constant * i128::from(scale);
            if !(-(1i128 << 31)..1i128 << 31).contains(&moved) {
                break;
            }
            index = peeled;
            displacement = moved as i64;
        }
        let block = self.parent(gather);
        let state_input = self.state_input(gather);
        // The destination and the mask are made after the instruction that reads them.
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .reg("src1", Input::Empty)
            .reg("mask", Input::Empty);
        let (address, base_register) = self.indexed_address(base, scale, displacement)?;
        builder = builder.address("src2", address);
        let built = self.build(builder)?;
        // The destination starts as the pass-through value; where no lane keeps it, a zeroing
        // idiom, so that it does not wait for the register's last writer.
        let all_active = active.as_ref().is_some_and(|a| a.iter().all(|&x| x));
        if all_active || matchers::is_undef_or_poison(self.cx, passthru) {
            let zero = self.constant_bits(0, 0, bits)?;
            self.cx.set_operand(built.empty[0], Some(zero));
        } else if passthru == index {
            let copy = self.gather_copy(block, passthru, bits)?;
            self.cx.set_operand(built.empty[0], Some(copy));
        } else {
            self.set_or_enqueue(built.empty[0], passthru);
        }
        let mask_value: Option<ValueId> = if self.zmm {
            Some(match &active {
                None => match self.joined_compare_mask(block, gather, mask)? {
                    Some(register) => register,
                    None => self.mask_register(block, mask)?,
                },
                Some(active) if active.iter().all(|&x| x) => self
                    .build(MachineBuilder::new(KSET1W, block))?
                    .result("dst"),
                Some(active) => {
                    let bits: i64 = active
                        .iter()
                        .enumerate()
                        .filter(|&(_, &enabled)| enabled)
                        .map(|(i, _)| 1i64 << i)
                        .sum();
                    let constant = self.int_constant(&bits.into(), 32)?;
                    self.register_move(block, KMOVWkr, constant)?
                }
            })
        } else if let Some(active) = &active {
            // The lanes of the register beyond those the form gathers are ignored: set, they let
            // a mask of all ones be the `pcmpeqd` idiom.
            let mut mask_bits = 0u128;
            let mut high_bits = 0u128;
            for lane in 0..bits / lane_bits {
                if lane >= width || ((lane as usize) < lanes && active[lane as usize]) {
                    let lane_mask = if lane_bits == 64 {
                        u64::MAX as u128
                    } else {
                        (1u128 << lane_bits) - 1
                    };
                    let at = lane * lane_bits;
                    if at < 128 {
                        mask_bits |= lane_mask << at;
                    } else {
                        high_bits |= lane_mask << (at - 128);
                    }
                }
            }
            Some(self.constant_bits(mask_bits, high_bits, bits)?)
        } else if (lanes as u32) < width {
            // Two dword lanes of the four a dword-index form gathers: `vmovq` clears the lanes
            // the mask does not have.
            let input = self.vector_input(mask);
            let clear =
                self.build(MachineBuilder::new(VMOVZPQILo2PQIrr, block).reg("src", input))?;
            Some(clear.result("dst"))
        } else if mask == index || mask == passthru {
            Some(self.gather_copy(block, mask, bits)?)
        } else {
            // The instruction clears the mask; register allocation copies it first where it
            // lives on.
            self.set_or_enqueue(built.empty[1], mask);
            None
        };
        if let Some(mask_value) = mask_value {
            self.cx.set_operand(built.empty[1], Some(mask_value));
        }
        self.fill_indexed_address(&built.empty[2..], base_register, index);
        let state = Selected::Value(built.state().expect("a gather's state"));
        self.map_state(gather, state);
        let value = built.result("dst");
        self.map_value(result, value);
        Ok((state, value))
    }
}

/// Whether a gather can be selected with ZMM data or indices (Python's `gather_zmm_legal`). KMOVQ
/// copies and spills the mask; VPMOVD/Q2M can read an arbitrary mask, the YMM one of dword lanes
/// with VL.
pub fn gather_zmm_legal(
    cx: &crate::mir::Context,
    operation: crate::ir::OperationId,
    features: &crate::x86::features::Features,
) -> bool {
    use crate::x86::features::{FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVLX};
    if ![FeatureAVX512, FeatureBWI, FeatureDQI]
        .iter()
        .all(|&f| features.contains(f))
    {
        return false;
    }
    let ty = matchers::value_type(cx, matchers::result_value(cx, operation));
    let index = matchers::value_type(cx, matchers::data_inputs(cx, operation)[1]);
    let (LlvmType::Vector { element, .. }, LlvmType::Vector { element: index, .. }) = (&ty, &index)
    else {
        return false;
    };
    match **index {
        LlvmType::Integer(32) => true,
        LlvmType::Integer(64) => {
            matches!(
                **element,
                LlvmType::Integer(64) | LlvmType::Double | LlvmType::Pointer { address_space: 0 }
            ) || features.contains(FeatureVLX)
        }
        _ => false,
    }
}

/// Whether only the indices of a gather fill a ZMM register: those of qwords for dword data, which
/// two gathers of half of them serve too.
pub fn gather_wide_index(cx: &crate::mir::Context, operation: OperationId) -> bool {
    let ty = matchers::value_type(cx, matchers::result_value(cx, operation));
    let index = matchers::value_type(cx, matchers::data_inputs(cx, operation)[1]);
    let (LlvmType::Vector { element, .. }, LlvmType::Vector { element: index, .. }) = (&ty, &index)
    else {
        return false;
    };
    **index == LlvmType::Integer(64) && matches!(**element, LlvmType::Integer(32) | LlvmType::Float)
}

/// The gather instruction (Python's `_FORMS`) by lane bits (64, else 32), whether the lanes are
/// floating point, whether the indices are dwords (else qwords) and whether it is the Y form.
fn gather_form(lane_bits: u32, floating: bool, dword_indices: bool, ymm: bool) -> Opcode {
    match (lane_bits, floating, dword_indices, ymm) {
        (64, true, true, false) => VGATHERDPDrm,
        (64, true, true, true) => VGATHERDPDYrm,
        (64, true, false, false) => VGATHERQPDrm,
        (64, true, false, true) => VGATHERQPDYrm,
        (_, true, true, false) => VGATHERDPSrm,
        (_, true, true, true) => VGATHERDPSYrm,
        (_, true, false, false) => VGATHERQPSrm,
        (_, true, false, true) => VGATHERQPSYrm,
        (64, false, true, false) => VPGATHERDQrm,
        (64, false, true, true) => VPGATHERDQYrm,
        (64, false, false, false) => VPGATHERQQrm,
        (64, false, false, true) => VPGATHERQQYrm,
        (_, false, true, false) => VPGATHERDDrm,
        (_, false, true, true) => VPGATHERDDYrm,
        (_, false, false, false) => VPGATHERQDrm,
        (_, false, false, true) => VPGATHERQDYrm,
    }
}
