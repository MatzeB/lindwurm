//! Which vector masks live in AVX-512 mask registers (Python's `x86/isel/mask_groups.py`).
//!
//! `isel/vector_masks.rs` gives every mask integer lanes of all ones or zeros. A compare of 512-bit
//! vectors has no such result: it writes a mask register, and its lanes take a `vpmovm2*` more. For
//!
//! ```text
//! %a = sext <16 x i1> (icmp ult <16 x i32> %x, %y) to <16 x i32>
//! %b = sext <16 x i1> (icmp eq <16 x i32> %z, %w) to <16 x i32>
//! %m = trunc <16 x i32> (or %a, %b) to <16 x i16>
//! %r = blend of two <16 x i16> under %m
//! ```
//!
//! the lanes cost two `vpmovm2d`, a `vpord`, a `vpmovdw` and a `vpblendvb`; in mask registers it is
//! one `korw` and a `vpblendmw`.
//!
//! [`Selector::in_mask_register`] says whether a mask is selected there
//! ([`Selector::mask_group_register`]). The decision is one for a group of masks, those connected by
//! lane-wise casts and by the logic of masks, so that none of them is computed both ways: all or
//! none. A group can live in mask registers where
//!
//! - each mask is made by a compare, a constant, a cast or logic of masks, and
//! - is read only by these and by an `and` with data: one side of a blend `(m & a) | (~m & b)`,
//!   which becomes `vpblendm*`, or lanes to keep, a zero-masking move.
//!
//! It does where that takes fewer instructions (`saves()`). The answer holds for the function being
//! selected and is remembered in `Selector::mask_groups`.
use super::vectors::{element_bits, vector_bits, vector_shape};
use super::{Result, Selector};
use crate::ir::{OperandId, OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::regalloc::ordered::OrderedSet;

/// Loops with more compares than this would keep masks on the stack: there are seven mask
/// registers that can guard an instruction.
const MAX_COMPARES: usize = 7;

/// What the names of EVEX instructions have for the registers that hold vectors of `bits` bits.
pub(super) fn evex_size(bits: u32) -> &'static str {
    match bits {
        0..=128 => "Z128",
        256 => "Z256",
        _ => "Z",
    }
}

/// The instruction `name`, which the tables have.
pub(super) fn named(name: &str) -> Opcode {
    Opcode::by_name(name).unwrap_or_else(|| panic!("the instruction {name}"))
}

/// The masks that a mask is made of in mask registers.
type Sources = smallvec::SmallVec<[ValueId; 2]>;

impl Selector<'_> {
    /// Whether every lane of `value` is all ones or all zeros: a compare's mask, logic, integer
    /// casts and shuffles of masks, and constants of such lanes.
    pub(super) fn is_mask(&self, value: ValueId, depth: u32) -> bool {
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
    pub(super) fn complemented(&self, value: ValueId) -> Option<ValueId> {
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

    /// Whether every lane of `value` is the integer constant zero.
    pub(super) fn is_zero_vector(&self, value: ValueId) -> bool {
        if !matchers::matches(self.cx, value, &[GenericOp::Constant]) {
            return false;
        }
        matchers::is_zeroinitializer(self.cx, value)
            || matchers::int_lanes(self.cx, value).is_some_and(|lanes| {
                lanes
                    .iter()
                    .all(|lane| matches!(lane, matchers::IntLane::Value(0)))
            })
    }

    /// The sign bits of the lanes of constant `value`, lane 0 in bit 0; none where `value` is not
    /// a constant of integer lanes.
    pub(super) fn constant_mask_bits(&self, value: ValueId) -> Option<u64> {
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

    /// Whether no lane of integer vector `value` has its sign bit set, also the bits of an
    /// `llvm.fabs`.
    pub(super) fn sign_bits_clear(&self, value: ValueId) -> bool {
        let known = crate::isel::generic_analysis::known_bits::value_known_bits(
            self.cx,
            Some(self.source),
            value,
            0,
        );
        if known.is_some_and(|known| known.zero.bit(u64::from(known.bits) - 1)) {
            return true;
        }
        let Some(source) = self.cast_lanes(value) else {
            return false;
        };
        matchers::matches(self.cx, source, &[GenericOp::BuiltinCall])
            && matchers::defining_op(self.cx, source)
                .and_then(|call| matchers::callee_name(self.cx, call))
                .is_some_and(|name| name.starts_with("llvm.fabs."))
    }

    /// Whether the mask `value`, integer lanes of all ones or zeros, is selected into a mask
    /// register.
    pub(super) fn in_mask_register(&mut self, value: ValueId) -> Result<bool> {
        if let Some(&known) = self.mask_groups.get(&value) {
            return Ok(known);
        }
        // All forms: lanes of any width in registers of any size, and masks back to lanes. CPUs
        // with AVX-512 have them, but for the first ones.
        let forms = [FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVLX];
        if !forms.iter().all(|&f| self.policy.features.contains(f)) || !self.is_mask(value, 0) {
            return Ok(false);
        }
        let mut members: OrderedSet<ValueId> = OrderedSet::default();
        members.insert(value);
        let decision = self.collect_masks(&mut members) && self.saves(&members)?;
        for member in members.iter() {
            self.mask_groups.insert(member, decision);
        }
        Ok(decision)
    }

    /// The compare whose mask `value` is, sign-extended to lanes.
    fn compare_of(&self, value: ValueId) -> Option<OperationId> {
        if !matchers::matches(self.cx, value, &[GenericOp::Sext]) {
            return None;
        }
        let source = matchers::input_value(self.cx, value, 0);
        if !self.has_bit_lanes(source) {
            return None;
        }
        matchers::defining_op(self.cx, source).filter(|&owner| {
            matches!(
                GenericOp::from_id(self.cx.opcode(owner)),
                Some(GenericOp::Icmp | GenericOp::Fcmp)
            )
        })
    }

    fn has_bit_lanes(&self, value: ValueId) -> bool {
        let ty = matchers::value_type(self.cx, value);
        matches!(ty, LlvmType::Vector { element, .. } if *element == LlvmType::Integer(1))
    }

    /// The mask that `value` is, at another lane width or as other lanes of the same one: in a mask
    /// register both are the same.
    fn cast_of(&self, value: ValueId) -> Option<ValueId> {
        if matchers::matches(self.cx, value, &[GenericOp::Sext, GenericOp::Trunc])
            && self.compare_of(value).is_none()
        {
            return (!self.has_bit_lanes(value)).then(|| matchers::input_value(self.cx, value, 0));
        }
        self.cast_lanes(value)
    }

    /// The masks that the mask `value` is made of in mask registers, none for a compare or a
    /// constant; None where it cannot be made there.
    fn made_of(&self, value: ValueId) -> Option<Sources> {
        if self.compare_of(value).is_some() || self.constant_mask_bits(value).is_some() {
            return Some(Sources::new());
        }
        let owner = matchers::defining_op(self.cx, value)?;
        if let Some(source) = self.cast_of(value) {
            return Some(Sources::from_slice(&[source]));
        }
        if !self.is_logic(owner) || !self.is_mask(value, 0) {
            return None;
        }
        Some(match self.complemented(value) {
            None => matchers::data_inputs(self.cx, owner).into_iter().collect(),
            Some(negated) => Sources::from_slice(&[negated]),
        })
    }

    fn is_logic(&self, operation: OperationId) -> bool {
        matches!(
            GenericOp::from_id(self.cx.opcode(operation)),
            Some(GenericOp::And | GenericOp::Or | GenericOp::Xor)
        )
    }

    fn lane_count(&self, value: ValueId) -> Option<u64> {
        vector_shape(&matchers::value_type(self.cx, value)).map(|(count, _)| count)
    }

    /// Add to `members` all masks connected with the first one. Whether the group can live in mask
    /// registers; the members found until then are not the whole group where it cannot.
    fn collect_masks(&self, members: &mut OrderedSet<ValueId>) -> bool {
        let mut worklist: Vec<ValueId> = members.iter().collect();
        let lanes = self.lane_count(worklist[0]);
        while let Some(value) = worklist.pop() {
            let Some(mut connected) = self.made_of(value) else {
                return false;
            };
            if self.lane_count(value) != lanes {
                return false;
            }
            if self.constant_mask_bits(value).is_none() {
                // One may be shared with others.
                let uses = self.cx.value(value).uses().iter();
                connected.extend(uses.filter_map(|&use_| self.connected(value, use_)));
            }
            if let Some(compare) = self.compare_of(value) {
                let result = matchers::result_value(self.cx, compare);
                for &use_ in self.cx.value(result).uses() {
                    match self.reader(use_) {
                        Some((user, GenericOp::Sext)) => {
                            connected.push(matchers::result_value(self.cx, user));
                        }
                        _ => return false,
                    }
                }
            }
            for mask in connected {
                if members.insert(mask) {
                    worklist.push(mask);
                }
            }
        }
        true
    }

    /// The generic operation that reads `use_`; none for an edge.
    fn reader(&self, use_: OperandId) -> Option<(OperationId, GenericOp)> {
        let OperandOwner::Operation(user) = self.cx.operand(use_).owner else {
            return None;
        };
        GenericOp::from_id(self.cx.opcode(user)).map(|name| (user, name))
    }

    /// The mask that `use_` of the mask `value` makes of it.
    fn connected(&self, value: ValueId, use_: OperandId) -> Option<ValueId> {
        let (user, _) = self.reader(use_)?;
        let result = *self.cx.operation(user).results().first()?;
        self.made_of(result)?.contains(&value).then_some(result)
    }

    /// Whether anything outside the group of the mask `value` reads its lanes rather than keeps data
    /// under it, which takes a `vpmovm2*`.
    fn reads_lanes(&self, value: ValueId) -> bool {
        self.cx.value(value).uses().iter().any(|&use_| {
            self.connected(value, use_).is_none()
                && !matches!(self.reader(use_), Some((_, GenericOp::And)))
        })
    }

    /// Whether the group takes fewer instructions in mask registers than as lanes. Logic counts in
    /// favor of lanes: there `vpternlog` takes two operations at once, and the complement in a blend
    /// is free either way. A complement that others read counts against mask registers. Without that
    /// the group of the rounding and overflow tests in fbgemm's conversion to half moves there too:
    /// 2% fewer instructions, but 10% more cycles on Zen 5. Its logic is then one chain of `kandn`,
    /// `kand` and `kor`, and a mask register is spilled in the middle of it; which of the two costs
    /// the cycles is not known.
    fn saves(&self, members: &OrderedSet<ValueId>) -> Result<bool> {
        let (mut lanes, mut registers, mut logic) = (0, 0, 0);
        let mut compares: Vec<OperationId> = Vec::new();
        for value in members.iter() {
            let owner = matchers::defining_op(self.cx, value).expect("a mask's operation");
            let uses = self.cx.value(value).uses();
            registers += usize::from(self.reads_lanes(value));
            registers += uses
                .iter()
                .filter(|&&use_| self.folds_memory(value, use_))
                .count();
            if let Some(compare) = self.compare_of(value) {
                if !compares.contains(&compare) {
                    compares.push(compare);
                }
                lanes += self.extra_for_lanes(compare, value)?;
            } else if self.constant_mask_bits(value).is_some() {
                registers += 2;
            } else if matchers::matches(self.cx, value, &[GenericOp::Sext, GenericOp::Trunc]) {
                lanes += 1;
            } else if self.is_logic(owner) {
                if self.complemented(value).is_none() {
                    logic += 1;
                } else if !uses.iter().all(|&use_| self.takes_complement(use_)) {
                    registers += 1;
                }
            }
        }
        Ok(compares.len() <= MAX_COMPARES && lanes > registers + logic / 2)
    }

    /// Whether `use_` is an `and` of the lanes of `mask` with a constant or a load, which it reads
    /// from memory where a masked move takes a register.
    fn folds_memory(&self, mask: ValueId, use_: OperandId) -> bool {
        let Some((user, GenericOp::And)) = self.reader(use_) else {
            return false;
        };
        !self.takes_complement(use_)
            && matchers::data_inputs(self.cx, user)
                .into_iter()
                .any(|data| {
                    data != mask
                        && matchers::matches(self.cx, data, &[GenericOp::Constant, GenericOp::Load])
                })
    }

    /// Whether `use_` reads a complemented mask for free: an `and` of masks, `kandn`, or one that
    /// only an `or` reads, the other side of a blend.
    fn takes_complement(&self, use_: OperandId) -> bool {
        let Some((user, GenericOp::And)) = self.reader(use_) else {
            return false;
        };
        let result = matchers::result_value(self.cx, user);
        self.is_mask(result, 0)
            || self
                .cx
                .value(result)
                .uses()
                .iter()
                .all(|&reader| matches!(self.reader(reader), Some((_, GenericOp::Or))))
    }

    /// The instructions that `compare` takes beyond one to make the lanes of the mask `value`
    /// (`select_mask()`). With none the packed compare and its variable blend stay: their latency is
    /// lower.
    fn extra_for_lanes(&self, compare: OperationId, value: ValueId) -> Result<usize> {
        let inputs = matchers::data_inputs(self.cx, compare);
        let compared = matchers::value_type(self.cx, inputs[0]);
        if vector_bits(&compared)? >= 512 {
            return Ok(1);
        }
        let ty = matchers::value_type(self.cx, value);
        let width = |ty: &LlvmType| element_bits(vector_shape(ty).ok_or("not a vector")?.1);
        let extra = usize::from(width(&compared)? != width(&ty)?);
        let GenericProps::Compare(props) = matchers::generic(self.cx, compare) else {
            return Err("a comparison without its predicate".into());
        };
        let simple = if self.cx.opcode(compare) == GenericOp::Fcmp.id() {
            !matches!(props.pred, Predicate::Ueq | Predicate::One)
        } else if matches!(props.pred, Predicate::Ugt | Predicate::Ult) {
            let samesign = crate::mir::generic::Flags::keyword_bit("samesign").expect("samesign");
            props.flags.contains(samesign)
                || (self.sign_bits_clear(inputs[0]) && self.sign_bits_clear(inputs[1]))
        } else {
            matches!(props.pred, Predicate::Eq | Predicate::Sgt | Predicate::Slt)
        };
        Ok(extra + usize::from(!simple))
    }

    /// The mask register of the mask `value`, which `in_mask_register()` puts there: a compare's
    /// own, `kand`, `kandn`, `kor`, `kxor` and `knot` for logic, and the same register for a cast,
    /// which keeps the lanes' bits. Each is made once, in the block of its operation. Bits above the
    /// lanes are undefined; the blends and moves that read it do not look at them.
    pub(super) fn mask_group_register(&mut self, mut value: ValueId) -> Result<ValueId> {
        while let Some(source) = self.cast_of(value) {
            value = source;
        }
        if let Some(compare) = self.compare_of(value) {
            return self.compare_into_mask(compare);
        }
        if self.constant_mask_bits(value).is_some() {
            let entry = self.entry;
            return self.mask_register(entry, value);
        }
        let owner = matchers::defining_op(self.cx, value).ok_or("a mask without an operation")?;
        if let Some(&known) = self.mask_registers.get(&owner) {
            return Ok(known);
        }
        let suffix = match self.lane_count(value).ok_or("not a vector")? {
            0..=16 => "W",
            17..=32 => "D",
            _ => "Q",
        };
        let block = self.parent(owner);
        let mask = if let Some(negated) = self.complemented(value) {
            let source = self.mask_group_register(negated)?;
            self.build(
                MachineBuilder::new(named(&format!("KNOT{suffix}kk")), block)
                    .reg("src", Input::Now(source)),
            )?
            .result("dst")
        } else {
            let inputs = matchers::data_inputs(self.cx, owner);
            let (mut a, mut b) = (inputs[0], inputs[1]);
            let mut name = match GenericOp::from_id(self.cx.opcode(owner)) {
                Some(GenericOp::And) => "KAND",
                Some(GenericOp::Or) => "KOR",
                Some(GenericOp::Xor) => "KXOR",
                _ => return Err("no logic of masks".into()),
            };
            if name == "KAND" {
                if self.complemented(b).is_some() {
                    (a, b) = (b, a);
                }
                if let Some(kept) = self.complemented(a) {
                    (name, a) = ("KANDN", kept);
                }
            }
            let first = self.mask_group_register(a)?;
            let second = self.mask_group_register(b)?;
            self.build(
                MachineBuilder::new(named(&format!("{name}{suffix}kk")), block)
                    .reg("src1", Input::Now(first))
                    .reg("src2", Input::Now(second)),
            )?
            .result("dst")
        };
        self.mask_registers.insert(owner, mask);
        Ok(mask)
    }

    /// The lanes of the mask `value` in a mask register, for a reader that cannot take that
    /// (`vpmovm2*`).
    pub(super) fn mask_group_lanes(
        &mut self,
        operation: OperationId,
        value: ValueId,
    ) -> Result<ValueId> {
        let ty = matchers::value_type(self.cx, value);
        let (letter, size) = lane_names(&ty)?;
        let mask = self.mask_group_register(value)?;
        let block = self.parent(operation);
        let unpack = named(&format!("VPMOVM2{letter}{size}rk"));
        let built = self.build(MachineBuilder::new(unpack, block).reg("src", Input::Now(mask)))?;
        Ok(built.result("dst"))
    }

    /// `m & x` of a mask in a mask register: the zero-masking move of x, as
    /// `vmovdqa32 %zmm0, %zmm1 {%k1} {z}`.
    pub(super) fn masked_lanes(
        &mut self,
        operation: OperationId,
        inputs: &[ValueId],
        ty: &LlvmType,
    ) -> Result<Option<ValueId>> {
        for (mask, lanes) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
            if self.is_mask(lanes, 0) || !self.in_mask_register(mask)? {
                continue;
            }
            let (letter, size) = lane_names(ty)?;
            let name = match letter {
                "B" => "VMOVDQU8",
                "W" => "VMOVDQU16",
                "D" => "VMOVDQA32",
                _ => "VMOVDQA64",
            };
            let mask = self.mask_group_register(mask)?;
            let block = self.parent(operation);
            let lanes = self.vector_input(lanes);
            let built = self.build(
                MachineBuilder::new(named(&format!("{name}{size}rrkz")), block)
                    .reg("mask", Input::Now(mask))
                    .reg("src", lanes),
            )?;
            return Ok(Some(built.result("dst")));
        }
        Ok(None)
    }

    /// `a` where `mask` is set, else `b`, as `vpblendm*` under a mask register, as LLVM selects such
    /// a select with AVX-512; None for a mask that does not live in one.
    pub(super) fn masked_blend(
        &mut self,
        block: crate::ir::BlockId,
        mask: ValueId,
        a: ValueId,
        b: ValueId,
        ty: &LlvmType,
    ) -> Result<Option<ValueId>> {
        if !self.in_mask_register(mask)? {
            return Ok(None);
        }
        let (letter, size) = lane_names(ty)?;
        let register = self.mask_group_register(mask)?;
        let (b, a) = (self.vector_input(b), self.vector_input(a));
        let built = self.build(
            MachineBuilder::new(named(&format!("VPBLENDM{letter}{size}rrk")), block)
                .reg("mask", Input::Now(register))
                .reg("src1", b)
                .reg("src2", a),
        )?;
        Ok(Some(built.result("dst")))
    }
}

/// What the names of EVEX instructions have for the lanes of `ty` and for its registers.
fn lane_names(ty: &LlvmType) -> Result<(&'static str, &'static str)> {
    let (_, element) = vector_shape(ty).ok_or("not a vector")?;
    let letter = match element_bits(element)? {
        8 => "B",
        16 => "W",
        32 => "D",
        _ => "Q",
    };
    Ok((letter, evex_size(vector_bits(ty)?)))
}
