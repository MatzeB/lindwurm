//! Integer division and remainder (Python's `_isel_divrem` and `x86/isel/divrem.py`).
//!
//! Division by a constant (a multiplication by a magic number) and the fast 32-bit divide of a
//! 64-bit unsigned value are not selected yet.
use super::fold::Fold;
use super::{Result, Selected, Selector};
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::generic_analysis::bounds::dominated_upper_bound;
use crate::isel::rewrite::matchers;
use crate::mir::{FixedRegister, GenericOp, GenericProps, LlvmType, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::registers::Register;

#[derive(Clone, Copy, Debug)]
pub struct DivisionPair {
    pub first: OperationId,
    pub second: OperationId,
}

/// Whether `value` looks like a hash, which seldom fits 32 bits (Python `_likely_wide`): an XOR, a
/// multiplication by a constant wider than 32 bits, or a block argument fed only by such values. A
/// guarded divide would almost always take its wide path and only add the test; LLVM's
/// BypassSlowDivision does not guard these (isHashLikeValue()), and it gives up after 16
/// arguments.
fn likely_wide(cx: &crate::mir::Context, value: ValueId, visited: &mut HashSet<ValueId>) -> bool {
    let data = cx.value(value);
    match data.owner {
        ValueProducer::Block(owner) => {
            let block = cx.block(owner);
            // Without incoming edges, a parameter or what the unwinder passes.
            if block.incoming().is_empty() || block.properties.landing_pad {
                return false;
            }
            if visited.contains(&value) {
                return true;
            }
            if visited.len() >= 16 {
                return false;
            }
            visited.insert(value);
            let number = data.number();
            let incoming: Vec<ValueId> = block
                .incoming()
                .iter()
                .map(|&edge| {
                    let operand = cx.edge(edge).operands()[number];
                    cx.operand(operand).value.expect("an edge operand's value")
                })
                .collect();
            incoming.into_iter().all(|incoming| {
                matchers::matches(cx, incoming, &[GenericOp::Undef])
                    || matchers::matches(cx, incoming, &[GenericOp::Poison])
                    || likely_wide(cx, incoming, visited)
            })
        }
        ValueProducer::Operation(owner) => {
            if matchers::matches(cx, value, &[GenericOp::Xor]) {
                return true;
            }
            if matchers::matches(cx, value, &[GenericOp::Mul]) {
                for &operand in cx.operation(owner).operands() {
                    let Some(input) = cx.operand(operand).value else {
                        continue;
                    };
                    if let Some(constant) = matchers::int_constant(cx, input) {
                        let magnitude = if constant.sign() == num_bigint::Sign::Minus {
                            -constant - 1
                        } else {
                            constant.clone()
                        };
                        return magnitude.bits() >= 32;
                    }
                }
            }
            false
        }
    }
}

fn complement(op: GenericOp) -> Option<GenericOp> {
    Some(match op {
        GenericOp::Udiv => GenericOp::Urem,
        GenericOp::Urem => GenericOp::Udiv,
        GenericOp::Sdiv => GenericOp::Srem,
        GenericOp::Srem => GenericOp::Sdiv,
        _ => return None,
    })
}

fn ordinary_memory(cx: &crate::mir::Context, operation: OperationId) -> bool {
    match GenericOp::from_id(cx.opcode(operation)) {
        Some(GenericOp::Load) => {
            matches!(matchers::generic(cx, operation), GenericProps::Load(l) if !l.volatile && l.ordering.is_none())
        }
        Some(GenericOp::Store) => {
            matches!(matchers::generic(cx, operation), GenericProps::Store(s) if !s.volatile && s.ordering.is_none())
        }
        _ => false,
    }
}

fn follows(cx: &crate::mir::Context, first: OperationId, incoming: Option<ValueId>) -> bool {
    let mut seen = crate::hash::HashSet::default();
    let mut incoming = incoming;
    while let Some(value) = incoming {
        if !seen.insert(value) {
            return false;
        }
        match cx.value(value).owner {
            ValueProducer::Operation(owner) if owner == first => {
                return cx.value(value).ty == Type::State;
            }
            ValueProducer::Operation(owner)
                if cx.operation(owner).block == cx.operation(first).block
                    && ordinary_memory(cx, owner) =>
            {
                incoming = crate::mir::state::optional_input_state(cx, owner);
            }
            _ => return false,
        }
    }
    false
}

fn compatible(cx: &crate::mir::Context, first: OperationId, second: OperationId) -> bool {
    let first_op = GenericOp::from_id(cx.opcode(first));
    if first_op.and_then(complement) != GenericOp::from_id(cx.opcode(second)) {
        return false;
    }
    let first_result = matchers::result_value(cx, first);
    let second_result = matchers::result_value(cx, second);
    if matchers::value_type(cx, first_result) != matchers::value_type(cx, second_result) {
        return false;
    }
    if matchers::data_inputs(cx, first) != matchers::data_inputs(cx, second) {
        return false;
    }
    let before = crate::mir::state::optional_input_state(cx, first);
    let between = crate::mir::state::optional_input_state(cx, second);
    before == between || follows(cx, first, between)
}

/// Both members of each disjoint, state-compatible quotient/remainder pair that one native
/// divide can implement.
pub fn division_pairs(
    cx: &crate::mir::Context,
    function: &crate::mir::MIFunction,
) -> HashMap<OperationId, DivisionPair> {
    let mut result = HashMap::default();
    for &block in function.blocks(cx) {
        let mut previous: Option<OperationId> = None;
        for &operation in cx.block(block).operations() {
            let op = GenericOp::from_id(cx.opcode(operation));
            if op.and_then(complement).is_none() {
                if !ordinary_memory(cx, operation)
                    && cx
                        .operation(operation)
                        .results()
                        .iter()
                        .any(|&r| cx.value(r).ty == Type::State)
                {
                    previous = None;
                }
                continue;
            }
            let value = matchers::result_value(cx, operation);
            let divisor = matchers::operand_value(cx, cx.operation(operation).operands()[1]);
            let integer = matches!(matchers::value_type(cx, value), LlvmType::Integer(bits) if (1..=64).contains(&bits));
            if !integer || matchers::int_constant(cx, divisor).is_some() {
                previous = None;
                continue;
            }
            if let Some(first) = previous
                && compatible(cx, first, operation)
            {
                let pair = DivisionPair {
                    first,
                    second: operation,
                };
                result.insert(first, pair);
                result.insert(operation, pair);
                previous = None;
            } else {
                previous = Some(operation);
            }
        }
    }
    result
}

/// What a sequence of instructions for a division by a constant needs besides the builder.
struct Sequence<'a, 'b> {
    selector: &'a mut Selector<'b>,
    block: crate::ir::BlockId,
    width: u32,
    wide: bool,
}

impl Sequence<'_, '_> {
    fn binary(
        &mut self,
        opcode: Opcode,
        a: ValueId,
        b: Option<ValueId>,
        imm: Option<i128>,
    ) -> Result<ValueId> {
        let mut builder = MachineBuilder::new(opcode, self.block).reg("src1", a);
        if let Some(imm) = imm {
            builder = builder.imm("src2", imm);
        }
        if let Some(b) = b {
            builder = builder.reg("src2", b);
        }
        Ok(self.selector.build(builder)?.result("dst"))
    }

    fn shift_right(
        &mut self,
        value: ValueId,
        count: u32,
        arithmetic: bool,
        at: u32,
    ) -> Result<ValueId> {
        if count == 0 {
            return Ok(value);
        }
        let opcode = match (arithmetic, at == 64) {
            (true, true) => SAR64ri,
            (true, false) => SAR32ri,
            (false, true) => SHR64ri,
            (false, false) => SHR32ri,
        };
        self.binary(opcode, value, None, Some(i128::from(count)))
    }

    fn add(&mut self, a: ValueId, b: ValueId) -> Result<ValueId> {
        self.binary(if self.wide { ADD64rr } else { ADD32rr }, a, Some(b), None)
    }

    fn sub(&mut self, a: ValueId, b: ValueId) -> Result<ValueId> {
        self.binary(if self.wide { SUB64rr } else { SUB32rr }, a, Some(b), None)
    }

    fn negate(&mut self, a: ValueId) -> Result<ValueId> {
        self.binary(if self.wide { NEG64r } else { NEG32r }, a, None, None)
    }

    /// An instruction `opcode` of `a` and a 64-bit constant register, made before it (the
    /// constant is an argument of the instruction's creation).
    fn with_constant(&mut self, opcode: Opcode, a: ValueId, constant: i128) -> Result<ValueId> {
        let register = self
            .selector
            .int_constant(&num_bigint::BigInt::from(constant), 64)?;
        self.binary(opcode, a, Some(register), None)
    }

    fn multiply_constant(&mut self, value: ValueId, factor: i128) -> Result<ValueId> {
        if !self.wide {
            return self.binary(IMUL32rri, value, None, Some(factor & 0xFFFF_FFFF));
        }
        let signed_factor = if factor >= 1i128 << 63 {
            factor - (1i128 << 64)
        } else {
            factor
        };
        if (-(1i128 << 31)..(1i128 << 31)).contains(&signed_factor) {
            return self.binary(IMUL64rri32, value, None, Some(signed_factor));
        }
        self.with_constant(IMUL64rr, value, factor)
    }

    fn and_constant(&mut self, value: ValueId, mask: i128) -> Result<ValueId> {
        let mask = mask & ((1i128 << self.width) - 1);
        if !self.wide {
            return self.binary(AND32ri, value, None, Some(mask));
        }
        let signed_mask = if mask >= 1i128 << 63 {
            mask - (1i128 << 64)
        } else {
            mask
        };
        if (-(1i128 << 31)..(1i128 << 31)).contains(&signed_mask) {
            return self.binary(AND64ri32, value, None, Some(signed_mask));
        }
        self.with_constant(AND64rr, value, mask)
    }

    /// The high 64 bits of the 128-bit product.
    fn high_multiply(
        &mut self,
        value: ValueId,
        magic: i128,
        signed_multiply: bool,
    ) -> Result<ValueId> {
        if !signed_multiply
            && self
                .selector
                .policy
                .features
                .contains(crate::x86::features::FeatureBMI2)
        {
            let built = self.selector.build(
                MachineBuilder::new(MULX64Hrr, self.block)
                    .reg("rdx", value)
                    .reg("src", Input::Empty),
            )?;
            let constant = self
                .selector
                .int_constant(&num_bigint::BigInt::from(magic), 64)?;
            self.selector.cx.set_operand(built.empty[0], Some(constant));
            return Ok(built.result("dst"));
        }
        let opcode = if signed_multiply { IMUL64r } else { MUL64r };
        let built = self.selector.build(
            MachineBuilder::new(opcode, self.block)
                .reg("rax", value)
                .reg("src1", Input::Empty),
        )?;
        let constant = self
            .selector
            .int_constant(&num_bigint::BigInt::from(magic), 64)?;
        self.selector.cx.set_operand(built.empty[0], Some(constant));
        Ok(built.result("rdx"))
    }

    /// A 32-bit register made a 64-bit one, for a 64-bit product.
    fn extend_to_64(&mut self, value: ValueId, signed: bool) -> Result<ValueId> {
        let kind = if signed {
            super::extension::ExtensionKind::Sign
        } else {
            super::extension::ExtensionKind::Zero
        };
        if self.selector.is_extended(value, 32, kind, 64) {
            return Ok(value);
        }
        let opcode = if signed { MOVSX64rr32 } else { MOV32rr };
        let built = self
            .selector
            .build(MachineBuilder::new(opcode, self.block).reg("src", value))?;
        Ok(built.result("dst"))
    }

    fn cmov(
        &mut self,
        bits: u32,
        condition: crate::x86::operands::CondCode,
        flags: ValueId,
        otherwise: ValueId,
        selected: ValueId,
    ) -> Result<ValueId> {
        let opcode = if bits == 32 { CMOV32rr } else { CMOV64rr };
        let builder = MachineBuilder::new(opcode, self.block)
            .cond("cond", condition)
            .reg("eflags", flags)
            .reg("src1", otherwise)
            .reg("src2", selected);
        Ok(self.selector.build(builder)?.result("dst"))
    }
}

impl Selector<'_> {
    /// `x / divisor` or `x % divisor` for a non-zero constant, without a division
    /// (`isel/magic_division.py`). `largest`, where known, bounds an unsigned `x`; `exact` says
    /// that `divisor` divides `x` (a quotient only). `x` is extended to its register: 32 bits for
    /// `bits <= 32`, 64 above.
    #[allow(clippy::too_many_arguments)]
    fn divide_by_constant(
        &mut self,
        block: crate::ir::BlockId,
        x: ValueId,
        bits: u32,
        divisor: i128,
        signed: bool,
        remainder: bool,
        largest: Option<u128>,
        demanded: Option<u32>,
        exact: bool,
    ) -> Result<ValueId> {
        use crate::isel::magic_division as magic;
        use num_bigint::BigInt;
        use num_traits::ToPrimitive;
        let width = if bits <= 32 { 32 } else { 64 };
        let wide = width == 64;
        let mut s = Sequence {
            selector: self,
            block,
            width,
            wide,
        };
        let big = |value: i128| BigInt::from(value);
        let to_i128 = |value: &BigInt| value.to_i128().expect("a magic number fits");

        // The remainder from a quotient: `x - q * d`, on the divisor as the users read it.
        macro_rules! finish {
            ($quotient:expr) => {{
                let quotient: ValueId = $quotient;
                if !remainder {
                    return Ok(quotient);
                }
                // Users that read only the low `demanded` bits see the divisor as that many
                // bits, signed: `x % 255` stored as a byte is `x + q`.
                let mut factor = divisor;
                // No bit demanded: whatever the remainder, keep the divisor.
                if let Some(demanded) = demanded
                    && 0 < demanded
                    && demanded < width
                {
                    let low = to_i128(&magic::signed_low_bits(&big(divisor), demanded));
                    if low.abs() < divisor.abs() {
                        factor = low;
                    }
                }
                return if factor == -1 {
                    s.add(x, quotient)
                } else if factor == 1 {
                    s.sub(x, quotient)
                } else {
                    let product = s.multiply_constant(quotient, factor)?;
                    s.sub(x, product)
                };
            }};
        }

        if exact && !remainder {
            // The odd part's inverse undoes its multiplication modulo 2^width; the shift drops
            // the low zero bits the divisor's factors of two leave.
            let plan = magic::exact_division(&big(divisor), width);
            let shifted = s.shift_right(x, plan.shift, signed, width)?;
            let inverse = to_i128(&plan.inverse);
            if inverse == 1 {
                return Ok(shifted);
            }
            if inverse == (1i128 << width) - 1 {
                return s.negate(shifted);
            }
            return s.multiply_constant(shifted, inverse);
        }

        if signed {
            if divisor == 1 {
                finish!(x);
            }
            if divisor == -1 {
                let negated = s.negate(x)?;
                finish!(negated);
            }
            let magnitude = divisor.abs();
            if magnitude.count_ones() == 1 {
                let k = magnitude.trailing_zeros();
                // Add 2^k - 1 to a negative dividend so the shift rounds towards zero.
                let biased = if k == 1 {
                    let bias = s.shift_right(x, width - 1, false, width)?;
                    s.add(x, bias)?
                } else if k >= 32 {
                    let sign = s.shift_right(x, width - 1, true, width)?;
                    let bias = s.shift_right(sign, width - k, false, width)?;
                    s.add(x, bias)?
                } else {
                    let lea = if wide { LEA64r } else { LEA64_32r };
                    let address = crate::x86::builder::Address::base(
                        x,
                        i64::try_from(magnitude - 1).expect("small"),
                    );
                    let plus_bias = s
                        .selector
                        .build(MachineBuilder::new(lea, block).address("src", address))?
                        .result("dst");
                    let test = if wide { TEST64rr } else { TEST32rr };
                    let flags = s
                        .selector
                        .build(
                            MachineBuilder::new(test, block)
                                .reg("src1", x)
                                .reg("src2", x),
                        )?
                        .result("eflags");
                    s.cmov(
                        width,
                        crate::x86::operands::CondCode::SIGN,
                        flags,
                        x,
                        plus_bias,
                    )?
                };
                if remainder {
                    let masked = s.and_constant(biased, -magnitude)?;
                    return s.sub(x, masked);
                }
                let quotient = s.shift_right(biased, k, true, width)?;
                return if divisor < 0 {
                    s.negate(quotient)
                } else {
                    Ok(quotient)
                };
            }
            if bits <= 16 {
                // The magic number of the value's own width: the product of a sign-extended
                // value of at most 16 bits with it fits a 32-bit `imul`.
                let plan = magic::signed_division(&big(divisor), bits);
                let magic_value = to_i128(&plan.magic);
                let fix_up = (divisor > 0 && magic_value < 0) || (divisor < 0 && magic_value > 0);
                let product = s.binary(IMUL32rri, x, None, Some(magic_value & 0xFFFF_FFFF))?;
                let (t, sign);
                if fix_up {
                    let high = s.shift_right(product, bits, true, 32)?;
                    let corrected = if divisor > 0 {
                        s.add(high, x)?
                    } else {
                        s.sub(high, x)?
                    };
                    sign = s.shift_right(corrected, 31, false, 32)?;
                    t = s.shift_right(corrected, plan.shift, true, 32)?;
                } else {
                    sign = s.shift_right(product, 31, false, 32)?;
                    t = s.shift_right(product, bits + plan.shift, true, 32)?;
                }
                let sum = s.add(t, sign)?;
                finish!(sum);
            }
            let plan = magic::signed_division(&big(divisor), width);
            let magic_value = to_i128(&plan.magic);
            let fix_up = (divisor > 0 && magic_value < 0) || (divisor < 0 && magic_value > 0);
            let (t, sign);
            if wide {
                let mut high = s.high_multiply(x, magic_value, true)?;
                if fix_up {
                    high = if divisor > 0 {
                        s.add(high, x)?
                    } else {
                        s.sub(high, x)?
                    };
                }
                sign = s.shift_right(high, 63, false, 64)?;
                t = s.shift_right(high, plan.shift, true, 64)?;
            } else {
                let extended = s.extend_to_64(x, true)?;
                let product = s.binary(IMUL64rri32, extended, None, Some(magic_value))?;
                if fix_up {
                    let high = s.shift_right(product, 32, true, 64)?;
                    let corrected = if divisor > 0 {
                        s.add(high, x)?
                    } else {
                        s.sub(high, x)?
                    };
                    sign = s.shift_right(corrected, 31, false, 32)?;
                    t = s.shift_right(corrected, plan.shift, true, 32)?;
                } else {
                    // Bit 63 of the 64-bit product is the sign of its high half.
                    sign = s.shift_right(product, 63, false, 64)?;
                    t = s.shift_right(product, 32 + plan.shift, true, 64)?;
                }
            }
            let sum = s.add(t, sign)?;
            finish!(sum);
        }

        if divisor == 1 {
            finish!(x);
        }
        if divisor.count_ones() == 1 {
            let k = divisor.trailing_zeros();
            if remainder {
                return s.and_constant(x, divisor - 1);
            }
            return s.shift_right(x, k, false, width);
        }
        if let Some(largest) = largest
            && BigInt::from(largest) < big(divisor)
        {
            // Every dividend is below the divisor. No magic number either: for such a bound
            // nothing keeps its shift below the register's width.
            return if remainder {
                Ok(x)
            } else {
                s.selector.int_constant(&BigInt::ZERO, width)
            };
        }
        if let Some(largest) = largest
            && largest < (1u128 << width) - 1
        {
            let bounded = magic::bounded_unsigned_division(&big(divisor), &BigInt::from(largest));
            let bounded_magic = to_i128(&bounded.magic);
            if bounded_magic < 1i128 << 31
                && BigInt::from(largest) * &bounded.magic < (BigInt::from(1) << 64)
            {
                // largest >= divisor: 2^shift <= divisor * magic < 2^64.
                assert!(bounded.shift < 64, "{largest} / {divisor}");
                let operand = if wide { x } else { s.extend_to_64(x, false)? };
                let product = s.binary(IMUL64rri32, operand, None, Some(bounded_magic))?;
                let shifted = s.shift_right(product, bounded.shift, false, 64)?;
                finish!(shifted);
            }
        }
        let plan =
            magic::unsigned_division(&big(divisor), width, largest.map(BigInt::from).as_ref());
        let plan_magic = to_i128(&plan.magic);
        if wide {
            let mut operand = s.shift_right(x, plan.pre_shift, false, 64)?;
            if plan.increment {
                // x + 1, saturating at the top: the carry of the add taken back by the sbb.
                let add = s.selector.build(
                    MachineBuilder::new(ADD64ri32, block)
                        .imm("src2", 1)
                        .reg("src1", x),
                )?;
                let sbb = s.selector.build(
                    MachineBuilder::new(SBB64ri32, block)
                        .imm("src2", 0)
                        .reg("eflags", add.result("eflags"))
                        .reg("src1", add.result("dst")),
                )?;
                operand = sbb.result("dst");
            }
            let high = s.high_multiply(operand, plan_magic, false)?;
            let shifted = s.shift_right(high, plan.shift, false, 64)?;
            finish!(shifted);
        }
        if (plan.increment || plan.pre_shift != 0) && s.selector.policy.high_multiply_division {
            // The magic number of 33 bits that needs neither: at the top of a 64-bit one, the
            // high half of the product is the quotient, as LLVM's. One `mulx` where the increment
            // or shift, `imul` and shift are three operations deep.
            let bound = largest.unwrap_or((1u128 << width) - 1);
            let wide_plan = magic::bounded_unsigned_division(&big(divisor), &BigInt::from(bound));
            assert!(
                wide_plan.shift <= 64 && wide_plan.magic < BigInt::from(1) << wide_plan.shift,
                "a magic number at the top of 64 bits"
            );
            let operand = s.extend_to_64(x, false)?;
            let magic = to_i128(&(&wide_plan.magic << (64 - wide_plan.shift)));
            let high = s.high_multiply(operand, magic, false)?;
            finish!(high);
        }
        // A 32-bit shift zero-extends its result as any 32-bit write does.
        let mut operand = if plan.pre_shift != 0 {
            s.shift_right(x, plan.pre_shift, false, 32)?
        } else {
            s.extend_to_64(x, false)?
        };
        if plan.increment {
            // No overflow: a 32-bit dividend plus one still fits 64 bits.
            let address = crate::x86::builder::Address::base(operand, 1);
            operand = s
                .selector
                .build(MachineBuilder::new(LEA64r, block).address("src", address))?
                .result("dst");
        }
        let product = if plan_magic < 1i128 << 31 {
            s.binary(IMUL64rri32, operand, None, Some(plan_magic))?
        } else {
            s.with_constant(IMUL64rr, operand, plan_magic)?
        };
        let shifted = s.shift_right(product, 32 + plan.shift, false, 64)?;
        finish!(shifted);
    }

    /// An operand as an input: waiting for its selection unless it is selected already.
    pub(super) fn input_of(&self, value: ValueId) -> Input {
        if self.is_selected(value) {
            Input::Now(value)
        } else {
            Input::Later(value)
        }
    }

    pub(super) fn select_divrem_state(&mut self, instruction: OperationId) -> Result<Selected> {
        let (state, _) = self.divrem(instruction)?;
        Ok(state)
    }

    pub(super) fn select_divrem_value(&mut self, instruction: OperationId) -> Result<Selected> {
        let (_, value) = self.divrem(instruction)?;
        Ok(Selected::Value(value))
    }

    /// Normalize a narrow value to the actual LLVM width before a native divide.
    fn divrem_operand(
        &mut self,
        instruction: OperationId,
        block: crate::ir::BlockId,
        value: ValueId,
        bits: u32,
        signed: bool,
    ) -> Result<ValueId> {
        if bits == 32 || bits == 64 {
            return Ok(value);
        }
        if (bits == 8 || bits == 16)
            && let Some((load, address)) = self.match_load_address_operand(
                value,
                &Fold {
                    hoist_consumer: Some(instruction),
                    hoist_inputs: Some(vec![value]),
                    ..Fold::default()
                },
            )?
        {
            // The extending load needs only its address. Keep it at the original load's
            // state to avoid a cycle if the division absorbed the divisor's load.
            let opcode = match (signed, bits) {
                (true, 8) => MOVSX32rm8,
                (true, _) => MOVSX32rm16,
                (false, 8) => MOVZX32rm8,
                (false, _) => MOVZX32rm16,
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
        let source = self.input_of(value);
        if signed {
            if bits == 8 || bits == 16 {
                let opcode = if bits == 8 { MOVSX32rr8 } else { MOVSX32rr16 };
                return Ok(self
                    .build(MachineBuilder::new(opcode, block).reg("src", source))?
                    .result("dst"));
            }
            // Discard unused bits, then replicate the narrow sign bit.
            let shift = i128::from((if bits < 32 { 32 } else { 64 }) - bits);
            let (left, right) = if bits < 32 {
                (SHL32ri, SAR32ri)
            } else {
                (SHL64ri, SAR64ri)
            };
            let shifted = self.build(
                MachineBuilder::new(left, block)
                    .imm("src2", shift)
                    .reg("src1", source),
            )?;
            let result = self.build(
                MachineBuilder::new(right, block)
                    .imm("src2", shift)
                    .reg("src1", shifted.result("dst")),
            )?;
            return Ok(result.result("dst"));
        }
        if bits == 8 || bits == 16 {
            let opcode = if bits == 8 { MOVZX32rr8 } else { MOVZX32rr16 };
            return Ok(self
                .build(MachineBuilder::new(opcode, block).reg("src", source))?
                .result("dst"));
        }
        let mask = (1i128 << bits) - 1;
        if bits < 32 {
            let built = self.build(
                MachineBuilder::new(AND32ri, block)
                    .imm("src2", mask)
                    .reg("src1", source),
            )?;
            return Ok(built.result("dst"));
        }
        let built = self.build(
            MachineBuilder::new(AND64rr, block)
                .reg("src1", source)
                .reg("src2", Input::Empty),
        )?;
        let constant = self.int_constant(&num_bigint::BigInt::from(mask), 64)?;
        self.cx.set_operand(built.empty[0], Some(constant));
        Ok(built.result("dst"))
    }

    fn divrem(&mut self, instruction: OperationId) -> Result<(Selected, ValueId)> {
        let pair = self.divrem_pairs.get(&instruction).copied();
        let result_value = matchers::result_value(self.cx, instruction);
        if let Some(pair) = pair
            && instruction == pair.second
        {
            self.divrem(pair.first)?;
            let state = *self
                .state_map
                .get(&instruction)
                .ok_or("the pair's first division selected no state")?;
            let value = *self
                .value_map
                .get(&result_value)
                .ok_or("the pair's first division selected no value")?;
            return Ok((state, value));
        }
        let ty = matchers::value_type(self.cx, result_value);
        if matches!(ty, LlvmType::Vector { .. }) {
            let value = self.select_constant_divrem(instruction)?;
            let state = self.builtin_state(instruction)?;
            self.map_value(result_value, value);
            return Ok((state, value));
        }
        let LlvmType::Integer(width) = ty else {
            return Err("Integer division/remainder supports scalar widths 1 to 64".into());
        };
        if !(1..=64).contains(&width) {
            return Err("Integer division/remainder supports scalar widths 1 to 64".into());
        }
        let mut bits = width;
        let opcode_of = GenericOp::from_id(self.cx.opcode(instruction));
        let signed = matches!(opcode_of, Some(GenericOp::Sdiv | GenericOp::Srem));
        let remainder = matches!(opcode_of, Some(GenericOp::Srem | GenericOp::Urem));
        let block = self.parent(instruction);
        let inputs = matchers::data_inputs(self.cx, instruction);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if let Some(constant) = self.immediate_simple(rhs)
            && constant & ((1i128 << bits) - 1) != 0
        {
            let mask = (1i128 << bits) - 1;
            let mut divisor = constant & mask;
            if signed && divisor >> (bits - 1) != 0 {
                divisor -= 1i128 << bits;
            }
            let dividend = self.divrem_operand(instruction, block, lhs, bits, signed)?;
            let dividend = if self.is_selected(dividend) {
                dividend
            } else {
                self.select_value_now(dividend)?
                    .ok_or("cannot select the dividend")?
            };
            let demanded = crate::isel::generic_analysis::demanded_bits::demanded_low_bits(
                self.cx,
                result_value,
                crate::isel::generic_analysis::demanded_bits::DEMAND_DEPTH,
            );
            let largest = if signed {
                None
            } else {
                Some(
                    crate::isel::generic_analysis::bounds::unsigned_upper_bound(self.cx, lhs)
                        .min(mask as u128),
                )
            };
            let exact = matches!(matchers::generic(self.cx, instruction), GenericProps::BinOp(b)
                if b.flags.contains(crate::mir::generic::Flags::keyword_bit("exact").expect("exact")));
            let value = self.divide_by_constant(
                block,
                dividend,
                bits,
                divisor,
                signed,
                remainder,
                largest,
                Some(demanded),
                exact,
            )?;
            // Nothing traps any more: the division leaves the state as it was.
            let state = self.builtin_state(instruction)?;
            self.map_value(result_value, value);
            return Ok((state, value));
        }
        let narrow_unsigned = !signed && (bits == 8 || bits == 16);
        let mut guarded: Option<Opcode> = None;
        let source_block = self
            .cx
            .operation(instruction)
            .block
            .expect("a placed division");
        let dividend_fits = dominated_upper_bound(self.cx, lhs, source_block) < 1u128 << 32;
        if bits == 64 && !signed && dominated_upper_bound(self.cx, rhs, source_block) < 1u128 << 32
        {
            if dividend_fits {
                bits = 32;
            } else {
                guarded = Some(DIV64r_FAST32);
            }
        } else if bits == 64
            && self.policy.guard_wide_divisions
            && !likely_wide(self.cx, lhs, &mut HashSet::default())
            && !likely_wide(self.cx, rhs, &mut HashSet::default())
        {
            guarded = Some(if signed {
                IDIV64r_GUARDED
            } else if dividend_fits {
                DIV64r_SHORT_DIVIDEND
            } else {
                DIV64r_GUARDED
            });
        }
        // Fold only an exact-width divisor load. Promoting an odd or signed narrow divisor to the
        // wider form would otherwise over-read its storage. A guarded divide tests its divisor in
        // a register.
        let mut matched = if bits == width
            && (narrow_unsigned || bits == 32 || bits == 64)
            && guarded.is_none()
        {
            self.match_load_address_operand(rhs, &Fold::default())?
        } else {
            None
        };
        let mut state_input = self.state_input(instruction);
        if let Some((load, _)) = matched.as_ref() {
            match self.contract_load_state_public(*load, instruction) {
                Some(contracted) => state_input = contracted,
                None => matched = None,
            }
        }
        if !narrow_unsigned || bits == 8 {
            lhs = self.divrem_operand(instruction, block, lhs, bits, signed)?;
        }
        if matched.is_none() && !narrow_unsigned {
            rhs = self.divrem_operand(instruction, block, rhs, bits, signed)?;
        }
        if narrow_unsigned {
            // The byte division leaves quotient and remainder together in AX: a spill keeps both.
            let high_value = if bits == 16 {
                Some(self.int_constant(&num_bigint::BigInt::from(0), 32)?)
            } else {
                None
            };
            let opcode = match (matched.is_some(), bits) {
                (true, 8) => DIV8m,
                (true, _) => DIV16m,
                (false, 8) => DIV8r,
                (false, _) => DIV16r,
            };
            let word = |name: &str| {
                Type::Register(FixedRegister {
                    register: Register::by_text_name(name).expect("a register"),
                    subregister: Some(crate::x86::registers::sub_16bit),
                    early_clobber: false,
                })
            };
            let mut builder = MachineBuilder::new(opcode, block)
                .state(Input::Later(state_input))
                .reg("ax", self.input_of(lhs))
                .constraint("ax", word("rax"));
            if let Some(high_value) = high_value {
                builder = builder
                    .reg("dx", Input::Now(high_value))
                    .constraint("dx", word("rdx"));
            }
            if let Some((_, address)) = matched.as_ref() {
                builder = self.with_address(builder, "src1", address, false)?;
            } else {
                builder = builder.reg("src1", self.input_of(rhs));
            }
            let built = self.build(builder)?;
            let state = Selected::Value(built.state().expect("a division's state"));
            if let Some((load, _)) = matched {
                self.map_state(load, state);
            }
            let quotient = built.result("ax");
            let high = if bits == 8 {
                quotient
            } else {
                built.result("dx")
            };
            let quotient_value = self
                .build(
                    MachineBuilder::new(if bits == 8 { MOVZX32rr8 } else { MOVZX32rr16 }, block)
                        .reg("src", Input::Now(quotient)),
                )?
                .result("dst");
            let remainder_value = if bits == 8 {
                self.build(
                    MachineBuilder::new(MOVZX32rr8_NOREX, block).high_byte("src", Input::Now(high)),
                )?
                .result("dst")
            } else {
                self.build(MachineBuilder::new(MOVZX32rr16, block).reg("src", Input::Now(high)))?
                    .result("dst")
            };
            return self.finish_divrem(
                instruction,
                result_value,
                pair,
                remainder,
                state,
                quotient_value,
                remainder_value,
            );
        }
        let narrow = bits <= 32;
        let high_value;
        let opcode;
        if signed && guarded.is_none() {
            let extend = if narrow { CDQ } else { CQO };
            let (low_key, low_result, high_result) = if narrow {
                ("eax", "eax", "edx")
            } else {
                ("rax", "rax", "rdx")
            };
            let built =
                self.build(MachineBuilder::new(extend, block).reg(low_key, self.input_of(lhs)))?;
            lhs = built.result(low_result);
            high_value = Some(built.result(high_result));
            opcode = if narrow { IDIV32r } else { IDIV64r };
        } else {
            // MOV32 zeroes the whole register, including RDX's upper half for DIV64. Only the
            // short-dividend form of the guarded divides reads it.
            high_value = if guarded.is_none() || guarded == Some(DIV64r_SHORT_DIVIDEND) {
                Some(self.int_constant(&num_bigint::BigInt::from(0), 32)?)
            } else {
                None
            };
            opcode = if narrow {
                DIV32r
            } else {
                guarded.unwrap_or(DIV64r)
            };
        }
        let opcode = if matched.is_some() {
            match (signed, bits) {
                (true, 32) => IDIV32m,
                (false, 32) => DIV32m,
                (true, _) => IDIV64m,
                (false, _) => DIV64m,
            }
        } else {
            opcode
        };
        let (low, high, quotient, rest) = if narrow {
            ("eax", "edx", "eax", "edx")
        } else {
            ("rax", "rdx", "rax", "rdx")
        };
        let mut builder = MachineBuilder::new(opcode, block)
            .state(Input::Later(state_input))
            .reg(low, self.input_of(lhs));
        if let Some(high_value) = high_value {
            builder = builder.reg(high, Input::Now(high_value));
        }
        if let Some((_, address)) = matched.as_ref() {
            builder = self.with_address(builder, "src1", address, false)?;
        } else {
            builder = builder.reg("src1", self.input_of(rhs));
        }
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("a division's state"));
        if let Some((load, _)) = matched {
            self.map_state(load, state);
        }
        let quotient_value = built.result(quotient);
        let remainder_value = built.result(rest);
        self.finish_divrem(
            instruction,
            result_value,
            pair,
            remainder,
            state,
            quotient_value,
            remainder_value,
        )
    }

    /// Map a division's state and its result, and those of the other division of its pair.
    #[allow(clippy::too_many_arguments)] // the shared tail of `divrem()`
    fn finish_divrem(
        &mut self,
        instruction: OperationId,
        result_value: ValueId,
        pair: Option<DivisionPair>,
        remainder: bool,
        state: Selected,
        quotient_value: ValueId,
        remainder_value: ValueId,
    ) -> Result<(Selected, ValueId)> {
        let result = if remainder {
            remainder_value
        } else {
            quotient_value
        };
        self.map_state(instruction, state);
        self.map_value(result_value, result);
        if let Some(pair) = pair {
            let other = pair.second;
            let other_remainder = matches!(
                GenericOp::from_id(self.cx.opcode(other)),
                Some(GenericOp::Srem | GenericOp::Urem)
            );
            let other_result = if other_remainder {
                remainder_value
            } else {
                quotient_value
            };
            if self.state_input(other) == self.state_input(instruction) {
                self.map_state(other, state);
            } else {
                self.builtin_state(other)?;
            }
            let other_value = matchers::result_value(self.cx, other);
            self.map_value(other_value, other_result);
        }
        Ok((state, result))
    }
}
