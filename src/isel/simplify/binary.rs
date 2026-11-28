//! What the rules of integer binary operations share: constant folding, commuting a constant to
//! the right, and LLVM's simplifyAssociativeBinOp (Python's `isel/simplify/binary.py`).
use super::constant::{C, Const};
use super::context::{
    FLAG_DISJOINT, FLAG_NSW, IntLane, Props, Simplified, Sx, Term, as_constant, binary_operands,
    dominates_phi, incoming, int_constant, int_lanes, intrinsic_base, is_undef, is_zero, mask,
    phi_block, producer, property_flags, query, query_in, same, scalar, signed, splat, term_type,
    undef,
};
use super::poison::{POISON_FLAGS, can_create_poison, implies_poison};
use crate::ir::{OperationId, ValueProducer};
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Signed, ToPrimitive, Zero};

pub const COMMUTATIVE: [GenericOp; 5] = [
    GenericOp::Add,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Mul,
];
pub const DIVISIONS: [GenericOp; 4] = [
    GenericOp::Udiv,
    GenericOp::Sdiv,
    GenericOp::Urem,
    GenericOp::Srem,
];
pub const SHIFTS: [GenericOp; 3] = [GenericOp::Shl, GenericOp::Lshr, GenericOp::Ashr];

pub fn is_commutative(name: GenericOp) -> bool {
    COMMUTATIVE.contains(&name)
}

/// One lane, as LLVM's ConstantFoldBinaryInstruction: poison propagates; undef gives undef,
/// except that `undef ^ undef` is 0 and an undef `and` or `or` operand absorbs to 0 or all ones.
fn fold_lane(name: GenericOp, left: &IntLane, right: &IntLane, bits: u32) -> IntLane {
    let mask = mask(bits);
    if *left == IntLane::Poison || *right == IntLane::Poison {
        return IntLane::Poison;
    }
    if SHIFTS.contains(&name) {
        // An undefined amount may be too large: poison. An undefined value shifted is 0.
        let IntLane::Int(right) = right else {
            return IntLane::Poison;
        };
        let IntLane::Int(left) = left else {
            return IntLane::Int(BigInt::zero());
        };
        if *right >= BigInt::from(bits) {
            return IntLane::Poison;
        }
        let amount = right.to_usize().expect("below the width");
        return IntLane::Int(match name {
            GenericOp::Shl => (left << amount) & &mask,
            GenericOp::Lshr => left >> amount,
            _ if bits > 1 => (signed(left, bits) >> amount) & &mask,
            _ => left.clone(),
        });
    }
    if DIVISIONS.contains(&name) {
        // A zero or undefined divisor is poison, an undefined dividend 0.
        let IntLane::Int(right) = right else {
            return IntLane::Poison;
        };
        if right.is_zero() {
            return IntLane::Poison;
        }
        let IntLane::Int(left) = left else {
            return IntLane::Int(BigInt::zero());
        };
        if name == GenericOp::Udiv {
            return IntLane::Int(left / right);
        }
        if name == GenericOp::Urem {
            return IntLane::Int(left % right);
        }
        let (dividend, divisor) = (signed_low_bits(left, bits), signed_low_bits(right, bits));
        if dividend == -(BigInt::one() << (bits - 1)) && divisor == -BigInt::one() {
            return IntLane::Poison;
        }
        let mut quotient = dividend.abs() / divisor.abs();
        if dividend.is_negative() != divisor.is_negative() {
            quotient = -quotient;
        }
        if name == GenericOp::Sdiv {
            return IntLane::Int(quotient & mask);
        }
        return IntLane::Int((dividend - quotient * divisor) & mask);
    }
    if name == GenericOp::Mul && (left.is_undef() || right.is_undef()) {
        // undef * undef is undef, undef times an odd constant undef, else 0.
        if left.is_undef() && right.is_undef() {
            return left.clone();
        }
        let other = if left.is_undef() { right } else { left };
        let other = other.int().expect("a defined lane");
        return if other.bit(0) {
            IntLane::Undef
        } else {
            IntLane::Int(BigInt::zero())
        };
    }
    let (left, right) = match (left, right) {
        (IntLane::Int(left), IntLane::Int(right)) => (left, right),
        _ => {
            let both = left.is_undef() && right.is_undef();
            return match name {
                GenericOp::Xor if both => IntLane::Int(BigInt::zero()),
                GenericOp::And if !both => IntLane::Int(BigInt::zero()),
                GenericOp::Or if !both => IntLane::Int(mask),
                _ => IntLane::Undef,
            };
        }
    };
    IntLane::Int(match name {
        GenericOp::Mul => (left * right) & mask,
        GenericOp::Add => (left + right) & mask,
        GenericOp::Sub => (left - right) & mask,
        GenericOp::And => left & right,
        GenericOp::Or => left | right,
        GenericOp::Xor => left ^ right,
        other => panic!("{other:?} is no integer binary operation"),
    })
}

/// `left name right` of integer or integer vector constants, lane by lane; None if it does not
/// fold.
pub fn fold_int_binary(name: GenericOp, left: &C, right: &C, ty: &LlvmType) -> Option<C> {
    let LlvmType::Integer(bits) = scalar(ty) else {
        return None;
    };
    if left.is_poison() || right.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    let lanes_of = |constant: &C| {
        if constant.is_undef_or_poison() {
            Some(vec![IntLane::Undef])
        } else {
            int_lanes(constant)
        }
    };
    let (mut lefts, mut rights) = (lanes_of(left)?, lanes_of(right)?);
    let count = match ty {
        LlvmType::Vector { count, .. } => *count as usize,
        _ => 1,
    };
    if lefts.len() == 1 {
        lefts = vec![lefts[0].clone(); count];
    }
    if rights.len() == 1 {
        rights = vec![rights[0].clone(); count];
    }
    if lefts.len() != count || rights.len() != count {
        return None;
    }
    let lanes: Vec<IntLane> = lefts
        .iter()
        .zip(&rights)
        .map(|(lane, other)| fold_lane(name, lane, other, *bits))
        .collect();
    Some(int_constant(&lanes, ty))
}

/// LLVM's foldOrCommuteConstant: the folded constant if both operands are constants, else the
/// operands with a constant moved to the right of a commutative operation.
pub fn fold_or_commute(
    sx: &Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
) -> (Option<Simplified>, Term, Term) {
    let [left, right] = operands else {
        panic!("ValueError: a binary operation takes two operands");
    };
    let (left_constant, right_constant) = (as_constant(sx, left), as_constant(sx, right));
    if let Some(left_constant) = left_constant {
        if let Some(right_constant) = right_constant {
            return (
                fold_int_binary(name, &left_constant, &right_constant, ty).map(Term::Const),
                left.clone(),
                right.clone(),
            );
        }
        if is_commutative(name) {
            return (None, right.clone(), left.clone());
        }
    }
    (None, left.clone(), right.clone())
}

/// LLVM's simplifyAssociativeBinOp: reassociate `left name right` if the regrouped operation
/// simplifies completely, or returns an operand that already exists.
pub fn simplify_associative(
    sx: &mut Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let inner_left = binary_operands(sx, left, name);
    let inner_right = binary_operands(sx, right, name);
    let ask = |sx: &mut Sx<'_>, first: &Term, second: &Term| {
        query(
            sx,
            name,
            &[first.clone(), second.clone()],
            ty,
            recurse,
            Props::None,
        )
    };
    // "(A op B) op C" ==> "A op (B op C)"
    if let Some((a, b)) = &inner_left
        && let Some(value) = ask(sx, b, right)
    {
        if same(sx, &value, b) {
            return Some(left.clone());
        }
        if let Some(result) = ask(sx, a, &value) {
            return Some(result);
        }
    }
    // "A op (B op C)" ==> "(A op B) op C"
    if let Some((b, c)) = &inner_right
        && let Some(value) = ask(sx, left, b)
    {
        if same(sx, &value, b) {
            return Some(right.clone());
        }
        if let Some(result) = ask(sx, &value, c) {
            return Some(result);
        }
    }
    if !is_commutative(name) {
        return None;
    }
    // "(A op B) op C" ==> "(C op A) op B"
    if let Some((a, b)) = &inner_left
        && let Some(value) = ask(sx, right, a)
    {
        if same(sx, &value, a) {
            return Some(left.clone());
        }
        if let Some(result) = ask(sx, &value, b) {
            return Some(result);
        }
    }
    // "A op (B op C)" ==> "B op (C op A)"
    if let Some((b, c)) = &inner_right
        && let Some(value) = ask(sx, c, left)
    {
        if same(sx, &value, c) {
            return Some(right.clone());
        }
        if let Some(result) = ask(sx, b, &value) {
            return Some(result);
        }
    }
    None
}

/// The two operands of a binary operation, as Python unpacks them: `first, second =
/// operation.operands` raises ValueError for any other count, a division threading state
/// among them.
fn two_operands(sx: &Sx<'_>, operation: OperationId) -> (Term, Term) {
    let operands = sx.operands(operation);
    let [first, second] = operands[..] else {
        panic!(
            "ValueError: too many values to unpack (expected 2, got {})",
            operands.len()
        );
    };
    (Term::Value(first), Term::Value(second))
}

/// LLVM's threadBinOpOverSelect: `name` of a select operand (and the other operand) simplifies
/// if it does on both arms alike.
pub fn thread_over_select(
    sx: &mut Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let mut select = producer(sx, left, GenericOp::Select);
    let on_left = select.is_some();
    if select.is_none() {
        select = producer(sx, right, GenericOp::Select);
    }
    let select = select?;
    let true_value = Term::Value(sx.operand(select, 1));
    let false_value = Term::Value(sx.operand(select, 2));
    let ask = |sx: &mut Sx<'_>, first: &Term, second: &Term| {
        query(
            sx,
            name,
            &[first.clone(), second.clone()],
            ty,
            recurse,
            Props::None,
        )
    };
    let (true_result, false_result) = if on_left {
        (ask(sx, &true_value, right), ask(sx, &false_value, right))
    } else {
        (ask(sx, left, &true_value), ask(sx, left, &false_value))
    };
    if true_result.is_none() && false_result.is_none() {
        return None;
    }
    if let (Some(t), Some(f)) = (&true_result, &false_result)
        && same(sx, t, f)
    {
        return true_result;
    }
    if let Some(t) = &true_result
        && undef(sx, t)
    {
        return false_result;
    }
    if let Some(f) = &false_result
        && undef(sx, f)
    {
        return true_result;
    }
    if let (Some(t), Some(f)) = (&true_result, &false_result)
        && same(sx, t, &true_value)
        && same(sx, f, &false_value)
    {
        return Some(if on_left { left.clone() } else { right.clone() });
    }
    // One arm simplified to `x name y`, the other is that operation.
    if true_result.is_none() == false_result.is_none() {
        return None;
    }
    let simplified = true_result
        .clone()
        .or_else(|| false_result.clone())
        .expect("one arm simplified");
    let operation = producer(sx, &simplified, name)?;
    if property_flags(sx, Props::Op(operation)) & POISON_FLAGS != 0 {
        return None;
    }
    let unsimplified = if false_result.is_none() {
        &false_value
    } else {
        &true_value
    };
    let other_left = if on_left { unsimplified } else { left };
    let other_right = if on_left { right } else { unsimplified };
    let (first, second) = two_operands(sx, operation);
    if (same(sx, &first, other_left) && same(sx, &second, other_right))
        || (is_commutative(name) && same(sx, &second, other_left) && same(sx, &first, other_right))
    {
        return Some(simplified);
    }
    None
}

/// LLVM's threadBinOpOverPHI: `name` of a PHI operand and a value dominating it simplifies if it
/// does to one result for every incoming value but the PHI itself.
pub fn thread_over_phi(
    sx: &mut Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let (phi, other, on_left) = if phi_block(sx, left).is_some() {
        (left, right, true)
    } else if phi_block(sx, right).is_some() {
        (right, left, false)
    } else {
        return None;
    };
    let phi = phi.value().expect("a PHI is a value");
    if !dominates_phi(sx, other, phi) {
        return None;
    }
    let mut common: Option<Simplified> = None;
    for (source, value) in incoming(sx, phi) {
        if value == phi {
            continue;
        }
        let value = Term::Value(value);
        let operands = if on_left {
            [value, other.clone()]
        } else {
            [other.clone(), value]
        };
        // The incoming block's terminator is the context of its query.
        let result = query_in(
            sx,
            name,
            &operands,
            ty,
            recurse,
            Props::None,
            Some(source),
            true,
        );
        let result = result?;
        if let Some(common) = &common
            && !same(sx, &result, common)
        {
            return None;
        }
        common = Some(result);
    }
    common
}

/// LLVM's expandBinOp: `(B0 inner B1) name other` as `(B0 name other) inner (B1 name other)` if
/// both halves simplify, without relying on undef, and their combination is B or simplifies too.
#[allow(clippy::too_many_arguments)] // Python's _expand()
fn expand(
    sx: &mut Sx<'_>,
    name: GenericOp,
    term: &Term,
    other: &Term,
    inner: GenericOp,
    ty: &LlvmType,
    recurse: u32,
) -> Option<Simplified> {
    let (first, second) = binary_operands(sx, term, inner)?;
    let left = query_in(
        sx,
        name,
        &[first.clone(), other.clone()],
        ty,
        recurse,
        Props::None,
        None,
        false,
    )?;
    let right = query_in(
        sx,
        name,
        &[second.clone(), other.clone()],
        ty,
        recurse,
        Props::None,
        None,
        false,
    )?;
    if (same(sx, &left, &first) && same(sx, &right, &second))
        || (is_commutative(inner) && same(sx, &left, &second) && same(sx, &right, &first))
    {
        return Some(term.clone());
    }
    query(sx, inner, &[left, right], ty, recurse, Props::None)
}

/// LLVM's expandCommutativeBinOp: distribute `name` over an `inner` operand on either side.
pub fn expand_commutative(
    sx: &mut Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    inner: GenericOp,
    ty: &LlvmType,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    expand(sx, name, left, right, inner, ty, recurse)
        .or_else(|| expand(sx, name, right, left, inner, ty, recurse))
}

/// X if `term` is `sub 0, X` (with nsw if needed); poison lanes may stand in for zero.
fn negated(sx: &Sx<'_>, term: &Term, need_nsw: bool) -> Option<Term> {
    let operation = producer(sx, term, GenericOp::Sub)?;
    if !is_zero(sx, &Term::Value(sx.operand(operation, 0))) {
        return None;
    }
    if need_nsw && property_flags(sx, Props::Op(operation)) & FLAG_NSW == 0 {
        return None;
    }
    Some(Term::Value(sx.operand(operation, 1)))
}

/// LLVM's isKnownNegation: one is `0 - other`, or they are `A - B` and `B - A`; with `need_nsw`
/// the subtractions must not wrap.
pub fn is_known_negation(sx: &Sx<'_>, left: &Term, right: &Term, need_nsw: bool) -> bool {
    let (left_negated, right_negated) = (negated(sx, left, need_nsw), negated(sx, right, need_nsw));
    if left_negated.is_some_and(|n| same(sx, &n, right))
        || right_negated.is_some_and(|n| same(sx, &n, left))
    {
        return true;
    }
    let (Some(left_sub), Some(right_sub)) = (
        producer(sx, left, GenericOp::Sub),
        producer(sx, right, GenericOp::Sub),
    ) else {
        return false;
    };
    if need_nsw
        && property_flags(sx, Props::Op(left_sub))
            & property_flags(sx, Props::Op(right_sub))
            & FLAG_NSW
            == 0
    {
        return false;
    }
    let (a, b) = two_operands(sx, left_sub);
    let (c, d) = two_operands(sx, right_sub);
    same(sx, &a, &d) && same(sx, &b, &c)
}

fn is_state_term(sx: &Sx<'_>, term: &Term) -> bool {
    matches!(term, Term::Value(value) if sx.is_state(*value))
}

fn replace_operands(
    sx: &mut Sx<'_>,
    operation: OperationId,
    replacements: &[(Term, Term)],
    allow_refinement: bool,
    recurse: u32,
) -> Option<Vec<Term>> {
    let mut operands: Vec<Term> = Vec::new();
    let mut replaced = false;
    for value in sx.operands(operation) {
        let value = Term::Value(value);
        if is_state_term(sx, &value) {
            operands.push(value);
            continue;
        }
        let result =
            match simplify_with_replaced(sx, &value, replacements, recurse, allow_refinement) {
                None => value,
                Some(result) => {
                    replaced = replaced || !same(sx, &result, &value);
                    result
                }
            };
        if !sx.use_undef && is_undef(sx, &result) {
            return None;
        }
        operands.push(result);
    }
    replaced.then_some(operands)
}

/// LLVM's getBinOpIdentity (`right`: also those only on the right).
fn binary_identity(name: GenericOp, ty: &LlvmType, right: bool) -> Option<C> {
    use GenericOp::*;
    match name {
        Add | Or | Xor => int_constant_like(ty, &BigInt::zero()),
        And => int_constant_like(ty, &BigInt::from(-1)),
        Mul => int_constant_like(ty, &BigInt::one()),
        Sub | Shl | Lshr | Ashr if right => int_constant_like(ty, &BigInt::zero()),
        Udiv | Sdiv if right => int_constant_like(ty, &BigInt::one()),
        _ => None,
    }
}

/// LLVM's getBinOpAbsorber.
fn binary_absorber(name: GenericOp, ty: &LlvmType) -> Option<C> {
    match name {
        GenericOp::And | GenericOp::Mul => int_constant_like(ty, &BigInt::zero()),
        GenericOp::Or => int_constant_like(ty, &BigInt::from(-1)),
        _ => None,
    }
}

pub fn int_constant_like(ty: &LlvmType, value: &BigInt) -> Option<C> {
    let LlvmType::Integer(bits) = scalar(ty) else {
        return None;
    };
    let lanes = match ty {
        LlvmType::Vector { count, .. } => *count as usize,
        _ => 1,
    };
    Some(int_constant(
        &vec![IntLane::Int(value & mask(*bits)); lanes],
        ty,
    ))
}

/// The few folds simplifyWithOpsReplaced makes without refinement.
fn non_refining(
    sx: &Sx<'_>,
    operation: OperationId,
    operands: &[Term],
    replacements: &[(Term, Term)],
    ty: &LlvmType,
) -> Option<Simplified> {
    let name = GenericOp::from_id(sx.opcode(operation));
    if let Some(name) = name
        && (is_commutative(name)
            || SHIFTS.contains(&name)
            || DIVISIONS.contains(&name)
            || name == GenericOp::Sub)
    {
        let (left, right) = (&operands[0], &operands[1]);
        if let Some(identity) = binary_identity(name, ty, false)
            && same(sx, left, &Term::Const(identity))
        {
            return Some(right.clone());
        }
        if let Some(identity) = binary_identity(name, ty, true)
            && same(sx, right, &Term::Const(identity))
        {
            return Some(left.clone());
        }
        if matches!(name, GenericOp::And | GenericOp::Or) && same(sx, left, right) {
            if property_flags(sx, Props::Op(operation)) & FLAG_DISJOINT != 0 {
                return None;
            }
            return Some(left.clone());
        }
        if matches!(name, GenericOp::Sub | GenericOp::Xor)
            && replacements
                .iter()
                .any(|(_old, new)| same(sx, left, new) && same(sx, right, new))
        {
            return int_constant_like(ty, &BigInt::zero()).map(Term::Const);
        }
        if let Some(absorber) = binary_absorber(name, ty) {
            let absorber = Term::Const(absorber);
            let result = Term::Value(sx.mir.operation(operation).results()[0]);
            if (same(sx, left, &absorber) || same(sx, right, &absorber))
                && replacements
                    .iter()
                    .any(|(old, _new)| implies_poison(sx, &result, old, 0))
            {
                return Some(absorber);
            }
        }
    }
    if name == Some(GenericOp::Gep) && operands.len() == 2 && is_zero(sx, &operands[1]) {
        return Some(operands[0].clone());
    }
    if name == Some(GenericOp::BuiltinCall) {
        return non_refining_intrinsic(sx, operation, operands, ty);
    }
    None
}

/// `scmp`/`ucmp` of equal operands is 0, a min/max with its identity the other operand, if the
/// call has no poison-generating attributes.
fn non_refining_intrinsic(
    sx: &Sx<'_>,
    operation: OperationId,
    operands: &[Term],
    ty: &LlvmType,
) -> Option<Simplified> {
    let GenericProps::BuiltinCall(record) = sx.generic(operation) else {
        panic!("a builtin call without its properties");
    };
    let base = intrinsic_base(&record.callee_name);
    let arguments: Vec<&Term> = operands
        .iter()
        .filter(|operand| !is_state_term(sx, operand))
        .collect();
    let [left, right] = arguments[..] else {
        return None;
    };
    if matches!(base.as_str(), "llvm.scmp" | "llvm.ucmp") && same(sx, left, right) {
        return int_constant_like(ty, &BigInt::zero()).map(Term::Const);
    }
    let LlvmType::Integer(bits) = scalar(ty) else {
        return None;
    };
    let bits = *bits;
    let identity = match base.as_str() {
        "llvm.umax" => BigInt::zero(),
        "llvm.umin" => mask(bits),
        "llvm.smax" => BigInt::one() << (bits - 1),
        "llvm.smin" => (BigInt::one() << (bits - 1)) - 1,
        _ => return None,
    };
    if splat(sx, right).is_some_and(|v| v == identity) {
        return Some(left.clone());
    }
    if splat(sx, left).is_some_and(|v| v == identity) {
        return Some(right.clone());
    }
    None
}

/// LLVM's simplifyWithOpsReplaced: what `term` simplifies to with each `old` of `replacements`
/// replaced by its `new` in the operations it is computed by, at most `recurse` deep; None
/// unless that changes it. Without `allow_refinement` only folds that do not refine are made.
pub fn simplify_with_replaced(
    sx: &mut Sx<'_>,
    term: &Term,
    replacements: &[(Term, Term)],
    recurse: u32,
    allow_refinement: bool,
) -> Option<Simplified> {
    for (old, new) in replacements {
        if same(sx, term, old) {
            return Some(new.clone());
        }
    }
    let Term::Value(value) = term else {
        return None;
    };
    if recurse == 0 {
        return None;
    }
    if replacements
        .iter()
        .any(|(old, _new)| as_constant(sx, old).is_some())
    {
        return None;
    }
    let recurse = recurse - 1;
    let ValueProducer::Operation(operation) = sx.mir.value(*value).owner else {
        return None;
    };
    let name = GenericOp::from_id(sx.opcode(operation));
    if name == Some(GenericOp::Freeze) {
        return None;
    }
    let operands = replace_operands(sx, operation, replacements, allow_refinement, recurse);
    let ty = term_type(sx, term);
    let (Some(operands), Some(ty)) = (operands, ty) else {
        return None;
    };
    // An operation that is no generic one has no rule.
    let name = name?;
    if allow_refinement {
        // Python passes `operation.properties` here, not the operation.
        let result = query(sx, name, &operands, &ty, recurse, Props::Record(operation));
        // The query may give back the term itself: no replacement.
        return result.filter(|result| !same(sx, result, term));
    }
    if let Some(result) = non_refining(sx, operation, &operands, replacements, &ty) {
        return Some(result);
    }
    if !operands
        .iter()
        .filter(|operand| !is_state_term(sx, operand))
        .all(|operand| as_constant(sx, operand).is_some())
    {
        return None;
    }
    // Intrinsics are taken without their poison arguments, as LLVM does.
    if can_create_poison(sx, operation, name != GenericOp::BuiltinCall) {
        return None;
    }
    query(sx, name, &operands, &ty, recurse, Props::Op(operation))
}
