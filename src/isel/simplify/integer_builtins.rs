//! integer_builtins.md: the rules of integer intrinsic calls (Python's
//! `isel/simplify/integer_builtins.py`).
//!
//! `simplify_call()` handles a call of an intrinsic as LLVM 23's simplifyCall does: constant
//! folding of the call ([`fold_intrinsic`], ConstantFoldCall for the integer intrinsics, lane by
//! lane for vectors), poison propagation, then simplifyUnaryIntrinsic, simplifyBinaryIntrinsic
//! and the funnel-shift and fixed-point cases of simplifyIntrinsic. The operands of a call are
//! the callee, the arguments and, mostly, a state; other calls are left alone.
use super::constant::{C, Const};
use super::context::{
    IntLane, Props, QueryProperties, RECURSION_LIMIT, Simplified, Sx, Term, all_ones, as_constant,
    binary_operands, int_constant, int_lanes, intrinsic, is_all_ones, is_poison, is_zero,
    lane_count, mask, one, query_in, same, scalar, splat, splat_of, term_type, undef, zero,
};
use super::icmp::boolean_type;
use super::insert_extract_value::aggregate_constant;
use super::predicates::compare;
use super::value_tracking::is_known_power_of_two;
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint, Sign};
use num_traits::{One, Signed, ToPrimitive, Zero};

/// Intrinsics that are poison if an argument is (intrinsicPropagatesPoison).
pub const POISON_PROPAGATING: [&str; 31] = [
    "llvm.sadd.with.overflow",
    "llvm.uadd.with.overflow",
    "llvm.ssub.with.overflow",
    "llvm.usub.with.overflow",
    "llvm.smul.with.overflow",
    "llvm.umul.with.overflow",
    "llvm.sadd.sat",
    "llvm.uadd.sat",
    "llvm.ssub.sat",
    "llvm.usub.sat",
    "llvm.sshl.sat",
    "llvm.ushl.sat",
    "llvm.smul.fix",
    "llvm.smul.fix.sat",
    "llvm.umul.fix",
    "llvm.umul.fix.sat",
    "llvm.ctpop",
    "llvm.ctlz",
    "llvm.cttz",
    "llvm.abs",
    "llvm.smax",
    "llvm.smin",
    "llvm.umax",
    "llvm.umin",
    "llvm.scmp",
    "llvm.ucmp",
    "llvm.bitreverse",
    "llvm.bswap",
    "llvm.fshl",
    "llvm.fshr",
    "llvm.pext",
];

const MIN_MAX: [&str; 4] = ["llvm.smax", "llvm.smin", "llvm.umax", "llvm.umin"];

/// Python's `_INVERSE`.
fn inverse(name: &str) -> &'static str {
    match name {
        "llvm.smax" => "llvm.smin",
        "llvm.smin" => "llvm.smax",
        "llvm.umax" => "llvm.umin",
        "llvm.umin" => "llvm.umax",
        _ => panic!("KeyError: {name}"),
    }
}

/// Python's `_NON_STRICT`.
fn non_strict(name: &str) -> Predicate {
    match name {
        "llvm.smax" => Predicate::Sge,
        "llvm.smin" => Predicate::Sle,
        "llvm.umax" => Predicate::Uge,
        "llvm.umin" => Predicate::Ule,
        _ => panic!("KeyError: {name}"),
    }
}

/// MinMaxIntrinsic::getSaturationPoint, modulo 2**bits.
pub fn saturation_point(name: &str, bits: u32) -> BigInt {
    match name {
        "llvm.smax" => (BigInt::one() << (bits - 1)) - 1,
        "llvm.smin" => BigInt::one() << (bits - 1),
        "llvm.umax" => mask(bits),
        "llvm.umin" => BigInt::zero(),
        _ => panic!("KeyError: {name}"),
    }
}

// Constant folding

fn count_leading_zeros(value: &BigInt, bits: u32) -> BigInt {
    BigInt::from(bits) - BigInt::from(value.bits())
}

fn count_trailing_zeros(value: &BigInt, bits: u32) -> BigInt {
    match value.trailing_zeros() {
        Some(zeros) => BigInt::from(zeros),
        None => BigInt::from(bits),
    }
}

fn bit(value: &BigInt, index: u64) -> bool {
    value.bit(index)
}

fn deposit(value: &BigInt, mask: &BigInt, bits: u32) -> BigInt {
    let (mut result, mut position) = (BigInt::zero(), 0u64);
    for index in 0..u64::from(bits) {
        if bit(mask, index) {
            if bit(value, position) {
                result.set_bit(index, true);
            }
            position += 1;
        }
    }
    result
}

fn extract(value: &BigInt, mask: &BigInt, bits: u32) -> BigInt {
    let (mut result, mut position) = (BigInt::zero(), 0u64);
    for index in 0..u64::from(bits) {
        if bit(mask, index) {
            if bit(value, index) {
                result.set_bit(position, true);
            }
            position += 1;
        }
    }
    result
}

fn saturate(value: BigInt, bits: u32, signed: bool) -> BigInt {
    let (low, high) = if signed {
        (
            -(BigInt::one() << (bits - 1)),
            (BigInt::one() << (bits - 1)) - 1,
        )
    } else {
        (BigInt::zero(), mask(bits))
    };
    value.max(low).min(high) & mask(bits)
}

/// One lane of a call of defined integer constants; None for poison.
fn fold_lane(name: &str, lanes: &[BigInt], bits: u32, extra: &[BigInt]) -> Option<BigInt> {
    let mask = mask(bits);
    let a = &lanes[0];
    let zero = BigInt::zero();
    let b = lanes.get(1).unwrap_or(&zero);
    let (sa, sb) = (signed_low_bits(a, bits), signed_low_bits(b, bits));
    let first_extra = || extra.first().is_some_and(|e| !e.is_zero());
    match name {
        "llvm.ctpop" => Some(BigInt::from(a.magnitude().count_ones())),
        "llvm.ctlz" | "llvm.cttz" => {
            if a.is_zero() && first_extra() {
                return None;
            }
            if name == "llvm.ctlz" {
                return Some(count_leading_zeros(a, bits));
            }
            Some(count_trailing_zeros(a, bits))
        }
        "llvm.bswap" => {
            if !bits.is_multiple_of(16) {
                return None;
            }
            let mut bytes = a.magnitude().to_bytes_le();
            bytes.resize((bits / 8) as usize, 0);
            Some(BigInt::from_bytes_be(Sign::Plus, &bytes))
        }
        "llvm.bitreverse" => {
            let mut result = BigInt::zero();
            for index in 0..u64::from(bits) {
                if bit(a, index) {
                    result.set_bit(u64::from(bits) - 1 - index, true);
                }
            }
            Some(result)
        }
        "llvm.abs" => {
            if *a == BigInt::one() << (bits - 1) && first_extra() {
                return None;
            }
            Some(sa.abs() & mask)
        }
        "llvm.smax" => Some(sa.max(sb) & mask),
        "llvm.smin" => Some(sa.min(sb) & mask),
        "llvm.umax" => Some(a.max(b).clone()),
        "llvm.umin" => Some(a.min(b).clone()),
        "llvm.uadd.sat" => Some(saturate(a + b, bits, false)),
        "llvm.sadd.sat" => Some(saturate(sa + sb, bits, true)),
        "llvm.usub.sat" => Some(saturate(a - b, bits, false)),
        "llvm.ssub.sat" => Some(saturate(sa - sb, bits, true)),
        "llvm.pdep" => Some(deposit(a, b, bits)),
        "llvm.pext" => Some(extract(a, b, bits)),
        "llvm.fshl" | "llvm.fshr" => {
            let c = (&lanes[2] % BigInt::from(bits))
                .to_u32()
                .expect("below bits");
            if c == 0 {
                return Some(if name == "llvm.fshl" { a } else { b }.clone());
            }
            let joined: BigInt = (a << bits) | b;
            if name == "llvm.fshl" {
                return Some(((joined << c) >> bits) & mask);
            }
            Some((joined >> c) & mask)
        }
        "llvm.smul.fix" | "llvm.smul.fix.sat" => {
            let scale = extra.first().cloned().unwrap_or_default();
            // A shift past the product's bits leaves its sign, as Python's does.
            let limit = 2 * u64::from(bits) + 2;
            let shift = scale.to_u64().map_or(limit, |s| s.min(limit));
            let product: BigInt = (sa * sb) >> shift;
            if name == "llvm.smul.fix.sat" {
                return Some(saturate(product, bits, true));
            }
            Some(product & mask)
        }
        _ => None,
    }
}

fn overflow(name: &str, a: &BigInt, b: &BigInt, bits: u32) -> (BigInt, BigInt) {
    let mask = mask(bits);
    let (sa, sb) = (signed_low_bits(a, bits), signed_low_bits(b, bits));
    let (low, high) = (
        -(BigInt::one() << (bits - 1)),
        (BigInt::one() << (bits - 1)) - 1,
    );
    let flag = |overflowed: bool| BigInt::from(u8::from(overflowed));
    let signed_overflow = |total: &BigInt| flag(!(low <= *total && *total <= high));
    match name {
        "llvm.uadd.with.overflow" => {
            let total = a + b;
            let overflowed = flag(total > mask);
            (total & mask, overflowed)
        }
        "llvm.sadd.with.overflow" => {
            let total = sa + sb;
            let overflowed = signed_overflow(&total);
            (total & mask, overflowed)
        }
        "llvm.usub.with.overflow" => ((a - b) & mask, flag(a < b)),
        "llvm.ssub.with.overflow" => {
            let total = sa - sb;
            let overflowed = signed_overflow(&total);
            (total & mask, overflowed)
        }
        "llvm.umul.with.overflow" => {
            let total = a * b;
            let overflowed = flag(total > mask);
            (total & mask, overflowed)
        }
        _ => {
            let total = sa * sb;
            let overflowed = signed_overflow(&total);
            (total & mask, overflowed)
        }
    }
}

fn operand_lanes(constant: &Const, count: usize) -> Option<Vec<BigInt>> {
    let lanes = int_lanes(constant)?;
    if lanes.iter().any(IntLane::is_undef) {
        return None;
    }
    let mut values: Vec<BigInt> = lanes.iter().filter_map(|l| l.int().cloned()).collect();
    if values.len() == 1 && count > 1 {
        values = vec![values[0].clone(); count];
    }
    (values.len() == count).then_some(values)
}

/// The fields of a struct type, through an identified struct to its body.
fn struct_fields(ty: &LlvmType) -> Option<Vec<LlvmType>> {
    match &*ty.resolved() {
        LlvmType::Struct { fields, .. } => Some(fields.clone()),
        _ => None,
    }
}

/// integer-builtin.constant: a call of the intrinsic `name` on constants, or None if it is not
/// one of the integer intrinsics or does not fold.
pub fn fold_intrinsic(name: &str, arguments: &[C], ty: &LlvmType) -> Option<C> {
    let first = arguments.first()?;
    let first_type = first.ty();
    let LlvmType::Integer(bits) = scalar(first_type) else {
        return None;
    };
    let bits = *bits;
    let count = match first_type {
        LlvmType::Vector { count, .. } => *count as usize,
        _ => 1,
    };
    if name.ends_with(".with.overflow") && arguments.len() == 2 {
        let fields = struct_fields(ty)?;
        let a = operand_lanes(&arguments[0], count);
        let b = operand_lanes(&arguments[1], count);
        let (a, b) = (a?, b?);
        let results: Vec<(BigInt, BigInt)> = a
            .iter()
            .zip(&b)
            .map(|(x, y)| overflow(name, x, y, bits))
            .collect();
        let (value_type, flag_type) = (&fields[0], &fields[1]);
        let value = int_constant(
            &results
                .iter()
                .map(|r| IntLane::Int(r.0.clone()))
                .collect::<Vec<_>>(),
            value_type,
        );
        let flag = int_constant(
            &results
                .iter()
                .map(|r| IntLane::Int(r.1.clone()))
                .collect::<Vec<_>>(),
            flag_type,
        );
        return Some(aggregate_constant(vec![value, flag], ty));
    }
    let mut vector_operands = if matches!(name, "llvm.fshl" | "llvm.fshr") {
        3
    } else {
        1
    };
    if MIN_MAX.contains(&name)
        || matches!(
            name,
            "llvm.uadd.sat"
                | "llvm.sadd.sat"
                | "llvm.usub.sat"
                | "llvm.ssub.sat"
                | "llvm.pdep"
                | "llvm.pext"
                | "llvm.smul.fix"
                | "llvm.smul.fix.sat"
                | "llvm.scmp"
                | "llvm.ucmp"
        )
    {
        vector_operands = 2;
    }
    if arguments.len() < vector_operands {
        return None;
    }
    let operand_lanes: Vec<Option<Vec<BigInt>>> = arguments[..vector_operands]
        .iter()
        .map(|argument| operand_lanes(argument, count))
        .collect();
    let operand_lanes: Vec<Vec<BigInt>> = operand_lanes.into_iter().collect::<Option<_>>()?;
    let mut extra = Vec::new();
    for argument in &arguments[vector_operands..] {
        extra.push(splat_of(argument)?);
    }
    let LlvmType::Integer(result_bits) = scalar(ty) else {
        return None;
    };
    let result_bits = *result_bits;
    let mut results: Vec<IntLane> = Vec::new();
    for index in 0..count {
        let lanes: Vec<BigInt> = operand_lanes.iter().map(|l| l[index].clone()).collect();
        if matches!(name, "llvm.scmp" | "llvm.ucmp") {
            let (mut a, mut b) = (lanes[0].clone(), lanes[1].clone());
            if name == "llvm.scmp" {
                (a, b) = (signed_low_bits(&a, bits), signed_low_bits(&b, bits));
            }
            let value = if a == b {
                BigInt::zero()
            } else if a > b {
                BigInt::one()
            } else {
                -BigInt::one()
            };
            results.push(IntLane::Int(value & mask(result_bits)));
            continue;
        }
        let Some(folded) = fold_lane(name, &lanes, bits, &extra) else {
            if matches!(name, "llvm.ctlz" | "llvm.cttz" | "llvm.abs") {
                results.push(IntLane::Poison);
                continue;
            }
            return None;
        };
        results.push(IntLane::Int(folded & mask(result_bits)));
    }
    Some(int_constant(&results, ty))
}

// The rules

/// isICmpTrue with a fresh recursion budget.
fn icmp_true(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    use_undef: bool,
) -> bool {
    let Some(ty) = term_type(sx, left) else {
        return false;
    };
    let result = query_in(
        sx,
        GenericOp::Icmp,
        &[left.clone(), right.clone()],
        &boolean_type(&ty),
        RECURSION_LIMIT,
        Props::Query(QueryProperties {
            flags: 0,
            predicate: Some(predicate),
        }),
        None,
        use_undef,
    );
    result.is_some_and(|r| is_all_ones(sx, &r))
}

/// m_Negative: every concrete lane negative, poison lanes aside.
fn is_negative_constant(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(constant) = as_constant(sx, term) else {
        return false;
    };
    let (Some(lanes), LlvmType::Integer(bits)) = (int_lanes(&constant), scalar(constant.ty()))
    else {
        return false;
    };
    let concrete: Vec<&IntLane> = lanes.iter().filter(|l| **l != IntLane::Poison).collect();
    !concrete.is_empty()
        && concrete
            .iter()
            .all(|lane| lane.int().is_some_and(|v| !(v >> (bits - 1)).is_zero()))
}

pub fn int_constant_of(ty: &LlvmType, value: &BigInt) -> C {
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: an integer type");
    };
    int_constant(&vec![IntLane::Int(value & mask(*bits)); lane_count(ty)], ty)
}

/// simplifyUnaryIntrinsic.
fn unary(sx: &mut Sx<'_>, name: &str, x: &Term, ty: &LlvmType) -> Option<Simplified> {
    if matches!(name, "llvm.bswap" | "llvm.bitreverse")
        && let Some((inner, arguments)) = intrinsic(sx, x)
        && inner == name
    {
        return Some(Term::Value(arguments[0]));
    }
    if name == "llvm.ctpop" {
        if is_known_power_of_two(sx, x, false, 0) {
            return Some(Term::Const(one(ty)));
        }
        if let Some(known) = known_bits(sx, x, 0)
            && (&known.zero | BigUint::one()) == known.mask()
        {
            return Some(x.clone());
        }
    }
    None
}

/// foldMinMaxSharedOp.
fn min_max_shared(sx: &Sx<'_>, name: &str, first: &Term, second: &Term) -> Option<Simplified> {
    let (inner_name, inner_arguments) = intrinsic(sx, first)?;
    if !MIN_MAX.contains(&inner_name.as_str()) {
        return None;
    }
    let (x, y) = (
        Term::Value(inner_arguments[0]),
        Term::Value(inner_arguments[1]),
    );
    let other = intrinsic(sx, second);
    let mut shares = same(sx, second, &x) || same(sx, second, &y);
    if !shares
        && let Some((other_name, other_arguments)) = &other
        && MIN_MAX.contains(&other_name.as_str())
    {
        let (a, b) = (
            Term::Value(other_arguments[0]),
            Term::Value(other_arguments[1]),
        );
        shares = (same(sx, &a, &x) && same(sx, &b, &y)) || (same(sx, &a, &y) && same(sx, &b, &x));
    }
    if !shares {
        return None;
    }
    if inner_name == name {
        return Some(first.clone());
    }
    if inner_name == inverse(name) {
        return Some(second.clone());
    }
    None
}

/// integer-builtin.minmax-*.
fn min_max(
    sx: &mut Sx<'_>,
    name: &str,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: an integer type");
    };
    let bits = *bits;
    if same(sx, left, right) {
        return Some(left.clone());
    }
    let (mut left, mut right) = (left.clone(), right.clone());
    if as_constant(sx, &left).is_some() {
        std::mem::swap(&mut left, &mut right);
    }
    if undef(sx, &right) {
        return Some(Term::Const(int_constant_of(
            ty,
            &saturation_point(name, bits),
        )));
    }
    if let Some(constant) = splat(sx, &right) {
        if constant == saturation_point(name, bits) {
            return Some(Term::Const(int_constant_of(ty, &constant)));
        }
        if constant == saturation_point(inverse(name), bits) {
            return Some(left);
        }
        if let Some((inner_name, inner_arguments)) = intrinsic(sx, &left)
            && inner_name == name
        {
            for &operand in inner_arguments.iter().take(2) {
                if let Some(value) = complete(sx, &Term::Value(operand))
                    && compare(non_strict(name), &value, &constant, bits)
                {
                    return Some(left);
                }
            }
        }
    }
    let result =
        min_max_shared(sx, name, &left, &right).or_else(|| min_max_shared(sx, name, &right, &left));
    if result.is_some() {
        return result;
    }
    let predicate = non_strict(name);
    if icmp_true(sx, predicate, &left, &right, false) {
        return Some(left);
    }
    if icmp_true(sx, predicate, &right, &left, false) {
        return Some(right);
    }
    None
}

fn complete(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let constant = as_constant(sx, term)?;
    let lanes = int_lanes(&constant)?;
    if lanes.iter().any(IntLane::is_undef) {
        return None;
    }
    splat(sx, term)
}

/// simplifyBinaryIntrinsic.
fn binary(
    sx: &mut Sx<'_>,
    name: &str,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let constant = |c: C| Some(Term::Const(c));
    match name {
        "llvm.abs" => {
            if let Some((inner, _)) = intrinsic(sx, left)
                && inner == "llvm.abs"
            {
                return Some(left.clone());
            }
            None
        }
        "llvm.cttz" => {
            if let Some((shifted, amount)) = binary_operands(sx, left, GenericOp::Shl)
                && splat(sx, &shifted).is_some_and(|v| v.is_one())
            {
                return Some(amount);
            }
            None
        }
        "llvm.ctlz" => {
            if let Some((shifted, amount)) = binary_operands(sx, left, GenericOp::Lshr)
                && is_negative_constant(sx, &shifted)
            {
                return Some(amount);
            }
            if let Some((shifted, _)) = binary_operands(sx, left, GenericOp::Ashr)
                && is_negative_constant(sx, &shifted)
            {
                return constant(zero(ty));
            }
            None
        }
        _ if MIN_MAX.contains(&name) => min_max(sx, name, left, right, ty),
        "llvm.scmp" | "llvm.ucmp" => {
            if icmp_true(sx, Predicate::Eq, left, right, true) {
                return constant(zero(ty));
            }
            let signed = name == "llvm.scmp";
            let greater = if signed {
                Predicate::Sgt
            } else {
                Predicate::Ugt
            };
            if icmp_true(sx, greater, left, right, true) {
                return constant(one(ty));
            }
            let less = if signed {
                Predicate::Slt
            } else {
                Predicate::Ult
            };
            if icmp_true(sx, less, left, right, true) {
                return constant(int_constant_of(ty, &-BigInt::one()));
            }
            None
        }
        "llvm.usub.with.overflow" | "llvm.ssub.with.overflow" => {
            if same(sx, left, right) || undef(sx, left) || undef(sx, right) {
                return overflow_tuple(ty, &BigInt::zero()).map(Term::Const);
            }
            None
        }
        "llvm.uadd.with.overflow" | "llvm.sadd.with.overflow" => {
            if undef(sx, left) || undef(sx, right) {
                return overflow_tuple(ty, &-BigInt::one()).map(Term::Const);
            }
            None
        }
        "llvm.umul.with.overflow" | "llvm.smul.with.overflow" => {
            if is_zero(sx, left) || is_zero(sx, right) || undef(sx, left) || undef(sx, right) {
                return overflow_tuple(ty, &BigInt::zero()).map(Term::Const);
            }
            None
        }
        "llvm.uadd.sat" | "llvm.sadd.sat" => {
            if name == "llvm.uadd.sat" && (is_all_ones(sx, left) || is_all_ones(sx, right)) {
                return constant(all_ones(ty));
            }
            if undef(sx, left) || undef(sx, right) {
                return constant(all_ones(ty));
            }
            if is_zero(sx, right) {
                return Some(left.clone());
            }
            if is_zero(sx, left) {
                return Some(right.clone());
            }
            None
        }
        "llvm.usub.sat" | "llvm.ssub.sat" => {
            if name == "llvm.usub.sat" && (is_zero(sx, left) || is_all_ones(sx, right)) {
                return constant(zero(ty));
            }
            if same(sx, left, right) || undef(sx, left) || undef(sx, right) {
                return constant(zero(ty));
            }
            if is_zero(sx, right) {
                return Some(left.clone());
            }
            None
        }
        "llvm.pdep" | "llvm.pext" => {
            // integer-builtin.deposit-extract
            if is_zero(sx, left) || is_zero(sx, right) {
                return constant(zero(ty));
            }
            if is_all_ones(sx, right) {
                return Some(left.clone());
            }
            None
        }
        _ => None,
    }
}

/// `{value, false}` of an overflow intrinsic's result type.
fn overflow_tuple(ty: &LlvmType, value: &BigInt) -> Option<C> {
    let fields = struct_fields(ty)?;
    let (value_type, flag_type) = (&fields[0], &fields[1]);
    Some(aggregate_constant(
        vec![int_constant_of(value_type, value), zero(flag_type)],
        ty,
    ))
}

/// integer-builtin.funnel-shift and integer-builtin.funnel-reconstruct.
fn funnel(sx: &mut Sx<'_>, name: &str, arguments: &[Term], ty: &LlvmType) -> Option<Simplified> {
    let (a, b, amount) = (&arguments[0], &arguments[1], &arguments[2]);
    if undef(sx, a) && undef(sx, b) {
        return Some(Term::Const(Const::undef(ty.clone())));
    }
    let chosen = if name == "llvm.fshl" { a } else { b };
    if undef(sx, amount) {
        return Some(chosen.clone());
    }
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: an integer type");
    };
    let bits = BigInt::from(*bits);
    let count = complete(sx, amount);
    if let Some(count) = &count
        && (count % &bits).is_zero()
    {
        return Some(chosen.clone());
    }
    if is_zero(sx, a) && is_zero(sx, b) {
        return Some(Term::Const(zero(ty)));
    }
    if is_all_ones(sx, a) && is_all_ones(sx, b) {
        return Some(Term::Const(all_ones(ty)));
    }
    // fshl/fshr (lshr X, C1), (shl X, C2), S with C1 + C2 == W
    let low = binary_operands(sx, a, GenericOp::Lshr);
    let high = binary_operands(sx, b, GenericOp::Shl);
    if let (Some(low), Some(high), Some(count)) = (low, high, count)
        && same(sx, &low.0, &high.0)
    {
        let (c1, c2) = (complete(sx, &low.1), complete(sx, &high.1));
        let shift = if name == "llvm.fshl" { &c1 } else { &c2 };
        if let (Some(c1), Some(c2)) = (&c1, &c2)
            && c1 + c2 == bits
            && Some(&count % &bits) == *shift
        {
            return Some(low.0);
        }
    }
    None
}

/// integer-builtin.fixed-point-mul.
fn fixed_point(sx: &mut Sx<'_>, arguments: &[Term], ty: &LlvmType) -> Option<Simplified> {
    let (mut x, mut y, scale_term) = (&arguments[0], &arguments[1], &arguments[2]);
    if as_constant(sx, x).is_some() {
        std::mem::swap(&mut x, &mut y);
    }
    if is_zero(sx, y) || undef(sx, y) {
        return Some(Term::Const(zero(ty)));
    }
    let scale = splat(sx, scale_term);
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: an integer type");
    };
    if let Some(scale) = scale
        && scale < BigInt::from(*bits - 1)
        && splat(sx, y) == Some(BigInt::one() << scale.to_u32().expect("below bits"))
    {
        return Some(x.clone());
    }
    None
}

/// integer_builtins.md for a call of the intrinsic `name` (without type suffixes) on its data
/// arguments.
pub fn simplify_integer_call(
    sx: &mut Sx<'_>,
    name: &str,
    arguments: &[Term],
    ty: &LlvmType,
) -> Option<Simplified> {
    let defined: Vec<C> = arguments
        .iter()
        .filter_map(|argument| as_constant(sx, argument))
        .collect();
    if !arguments.is_empty()
        && defined.len() == arguments.len()
        && let Some(folded) = fold_intrinsic(name, &defined, ty)
    {
        return Some(Term::Const(folded));
    }
    if POISON_PROPAGATING.contains(&name) && arguments.iter().any(|a| is_poison(sx, a)) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    let first_field = struct_fields(ty).map(|fields| fields[0].clone());
    let element = scalar(first_field.as_ref().unwrap_or(ty));
    if !matches!(element, LlvmType::Integer(_)) {
        return None;
    }
    if matches!(name, "llvm.fshl" | "llvm.fshr") && arguments.len() == 3 {
        return funnel(sx, name, arguments, ty);
    }
    if matches!(name, "llvm.smul.fix" | "llvm.smul.fix.sat") && arguments.len() == 3 {
        return fixed_point(sx, arguments, ty);
    }
    if matches!(name, "llvm.ctpop" | "llvm.bswap" | "llvm.bitreverse") && !arguments.is_empty() {
        return unary(sx, name, &arguments[0], ty);
    }
    if arguments.len() == 2 {
        return binary(sx, name, &arguments[0], &arguments[1], ty);
    }
    None
}
