//! Saturating integer arithmetic on vectors before vector legalization (Python's
//! `isel/vector_saturation.py`): `form_saturating_arithmetic` rewrites what computes a saturating
//! sum or difference in other ways into `llvm.usub.sat` and `llvm.uadd.sat` where the target has
//! an instruction for the lanes, and narrows a saturating difference whose result is only
//! truncated; `expand_saturating_arithmetic` replaces a saturating operation the policy expands
//! by vector operations.
use super::integer_minmax::has_minmax_opcode;
use super::vector_actions::{X86VectorLegalization, saturating_kind, saturation_opcode};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::build_constant;
use crate::isel::rewrite::builder::{Const, replace_pure};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_intrinsics::builtin;
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

/// The orders of `a` and `b` in a compare that holds where `a - b` does not wrap below zero, and
/// where it does; each with whether it compares `b` with `a`.
const NO_BORROW: [(Predicate, bool); 4] = [
    (Predicate::Ugt, false),
    (Predicate::Uge, false),
    (Predicate::Ult, true),
    (Predicate::Ule, true),
];
const BORROW: [(Predicate, bool); 4] = [
    (Predicate::Ult, false),
    (Predicate::Ule, false),
    (Predicate::Ugt, true),
    (Predicate::Uge, true),
];

fn vector(ty: &LlvmType) -> Option<(u64, u32)> {
    match ty {
        LlvmType::Vector { count, element, .. } => match **element {
            LlvmType::Integer(bits) => Some((*count, bits)),
            _ => None,
        },
        _ => None,
    }
}

fn intrinsic_name(stem: &str, ty: &LlvmType) -> String {
    let (count, bits) = vector(ty).unwrap();
    format!("llvm.{stem}.v{count}i{bits}")
}

/// The integer every lane of a constant vector holds.
fn lane_constant(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<BigInt> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return None;
    }
    if matchers::is_zeroinitializer(cx.context, value) {
        return Some(BigInt::from(0));
    }
    matchers::splat_int(cx.context, value)
}

fn splat<X>(cx: &mut RewriteContext<'_, X>, ty: &LlvmType, value: impl Into<BigInt>) -> ValueId {
    let (count, bits) = vector(ty).unwrap();
    let modulus = BigInt::from(1) << bits;
    let mut value: BigInt = value.into() % &modulus;
    if value < BigInt::from(0) {
        value += &modulus;
    }
    if value >= BigInt::from(1) << (bits - 1) {
        value -= &modulus;
    }
    let lanes: Vec<String> = (0..count).map(|_| format!("i{bits} {value}")).collect();
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(ty.clone(), format!("<{}>", lanes.join(", "))),
    )
}

fn call(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    stem: &str,
    ty: &LlvmType,
    arguments: Vec<ValueId>,
) -> ValueId {
    builtin(cx, anchor, &intrinsic_name(stem, ty), ty, arguments)
}

fn operation_of(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    names: &[GenericOp],
) -> Option<OperationId> {
    let op = matchers::defining_op(cx.context, value)?;
    names
        .iter()
        .any(|n| n.id() == cx.context.opcode(op))
        .then_some(op)
}

fn compare_of(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
) -> Option<(Predicate, ValueId, ValueId)> {
    let compare = operation_of(cx, value, &[GenericOp::Icmp])?;
    let inputs = matchers::data_inputs(cx.context, compare);
    let GenericProps::Compare(record) = matchers::generic(cx.context, compare) else {
        return None;
    };
    Some((record.pred, inputs[0], inputs[1]))
}

fn is_compare(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    a: ValueId,
    b: ValueId,
    forms: &[(Predicate, bool)],
) -> bool {
    let Some((predicate, lhs, rhs)) = compare_of(cx, value) else {
        return false;
    };
    forms.iter().any(|&(form, swapped)| {
        predicate == form && (lhs, rhs) == if swapped { (b, a) } else { (a, b) }
    })
}

/// The kind and operands of the saturating operation a select computes: `a >u b ? a - b : 0` and
/// the like is `usub.sat(a, b)`, `a >u a + b ? -1 : a + b` is `uadd.sat(a, b)`.
fn saturating_select(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> Option<(&'static str, ValueId, ValueId)> {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (condition, yes, no) = (inputs[0], inputs[1], inputs[2]);
    for (difference, zero, forms) in [(yes, no, &NO_BORROW), (no, yes, &BORROW)] {
        if let Some(sub) = operation_of(cx, difference, &[GenericOp::Sub])
            && lane_constant(cx, zero) == Some(BigInt::from(0))
        {
            let operands = matchers::data_inputs(cx.context, sub);
            if is_compare(cx, condition, operands[0], operands[1], forms) {
                return Some(("usub", operands[0], operands[1]));
            }
        }
    }
    for (ones, total, wrapped) in [(yes, no, true), (no, yes, false)] {
        let Some(add) = operation_of(cx, total, &[GenericOp::Add]) else {
            continue;
        };
        if lane_constant(cx, ones) != Some(BigInt::from(-1)) {
            continue;
        }
        let Some((predicate, lhs, rhs)) = compare_of(cx, condition) else {
            continue;
        };
        let operands = matchers::data_inputs(cx.context, add);
        let (a, b) = (operands[0], operands[1]);
        // The sum wrapped where it is below either operand.
        let overflow = (predicate == Predicate::Ugt && rhs == total && (lhs == a || lhs == b))
            || (predicate == Predicate::Ult && lhs == total && (rhs == a || rhs == b));
        let no_overflow = (predicate == Predicate::Ule && rhs == total && (lhs == a || lhs == b))
            || (predicate == Predicate::Uge && lhs == total && (rhs == a || rhs == b));
        if if wrapped { overflow } else { no_overflow } {
            return Some(("uadd", a, b));
        }
    }
    None
}

/// `umax(a, b) - b` and `a - umin(a, b)`, `usub.sat(a, b)`.
fn saturating_difference(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> Option<(&'static str, ValueId, ValueId)> {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (lhs, rhs) = (inputs[0], inputs[1]);
    let ty = cx.value_type(cx.result(operation));
    if let Some(maximum) = operation_of(cx, lhs, &[GenericOp::BuiltinCall])
        && cx.callee_name(maximum).as_deref() == Some(intrinsic_name("umax", &ty).as_str())
        && cx.call_arguments(maximum).contains(&rhs)
    {
        let arguments = cx.call_arguments(maximum);
        let (x, y) = (arguments[0], arguments[1]);
        return Some(("usub", if y == rhs { x } else { y }, rhs));
    }
    if let Some(minimum) = operation_of(cx, rhs, &[GenericOp::BuiltinCall])
        && cx.callee_name(minimum).as_deref() == Some(intrinsic_name("umin", &ty).as_str())
        && cx.call_arguments(minimum).contains(&lhs)
    {
        let arguments = cx.call_arguments(minimum);
        let (x, y) = (arguments[0], arguments[1]);
        return Some(("usub", lhs, if y == lhs { x } else { y }));
    }
    None
}

impl X86VectorLegalization {
    /// SSE2's `padds`, `paddus`, `psubs` and `psubus` of bytes and words.
    pub fn native_saturation(&self, kind: &str, ty: &LlvmType) -> bool {
        vector(ty).is_some_and(|(_, bits)| saturation_opcode(&format!("{kind}.sat"), bits))
    }

    pub fn native_minmax(&self, kind: &str, ty: &LlvmType) -> bool {
        vector(ty).is_some_and(|(_, bits)| has_minmax_opcode(kind, bits, &self.features))
    }
}

fn form(cx: Cx<'_, '_>, operation: OperationId, policy: &X86VectorLegalization) -> bool {
    let opcode = cx.context.opcode(operation);
    let is_select = opcode == GenericOp::Select.id();
    if !is_select && opcode != GenericOp::Sub.id() {
        return false;
    }
    let ty = cx.value_type(cx.result(operation));
    if vector(&ty).is_none() {
        return false;
    }
    let found = if is_select {
        saturating_select(cx, operation)
    } else {
        saturating_difference(cx, operation)
    };
    let Some((kind, a, b)) = found else {
        return false;
    };
    if !policy.native_saturation(kind, &ty) {
        return false;
    }
    let replacement = call(cx, operation, &format!("{kind}.sat"), &ty, vec![a, b]);
    replace_pure(cx.context, operation, replacement);
    true
}

/// `usub.sat(zext x, y)` that only truncations to the type of `x` read as
/// `usub.sat(x, trunc(umin(y, m)))`, `m` the largest value of that type.
fn narrow(cx: Cx<'_, '_>, operation: OperationId, policy: &X86VectorLegalization) -> bool {
    if saturating_kind(cx, operation) != Some("usub") {
        return false;
    }
    let result = cx.result(operation);
    let uses = cx.context.value(result).uses().to_vec();
    let users: Vec<OperationId> = uses
        .iter()
        .filter_map(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(o) => Some(o),
            _ => None,
        })
        .collect();
    if users.is_empty()
        || users.len() != uses.len()
        || users
            .iter()
            .any(|&u| cx.context.opcode(u) != GenericOp::Trunc.id())
    {
        return false;
    }
    let ty = cx.value_type(cx.result(users[0]));
    let wide = cx.value_type(result);
    if vector(&ty).is_none() || users.iter().any(|&u| cx.value_type(cx.result(u)) != ty) {
        return false;
    }
    let arguments = cx.call_arguments(operation);
    let (x, y) = (arguments[0], arguments[1]);
    let Some(extension) = operation_of(cx, x, &[GenericOp::Zext]) else {
        return false;
    };
    let narrow_value = matchers::data_inputs(cx.context, extension)[0];
    if cx.value_type(narrow_value) != ty
        || !policy.native_saturation("usub", &ty)
        || policy.native_saturation("usub", &wide)
    {
        return false;
    }
    let (_, bits) = vector(&ty).unwrap();
    let limit = (BigInt::from(1) << bits) - 1;
    let source = operation_of(cx, y, &[GenericOp::Zext]);
    let constant = lane_constant(cx, y);
    let bound: ValueId = if let Some(source) =
        source.filter(|&s| cx.value_type(matchers::data_inputs(cx.context, s)[0]) == ty)
    {
        matchers::data_inputs(cx.context, source)[0]
    } else if let Some(constant) = constant {
        let (_, wide_bits) = vector(&wide).unwrap();
        let masked: BigInt = constant & ((BigInt::from(1) << wide_bits) - 1);
        splat(cx, &ty, masked.min(limit))
    } else {
        let constant = splat(cx, &wide, limit);
        let clamped = call(cx, operation, "umin", &wide, vec![y, constant]);
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Trunc,
            &ty,
            &[clamped],
            crate::mir::generic::Cast::new(),
        )
    };
    let mut narrowed = None;
    for user in users {
        let made = call(cx, user, "usub.sat", &ty, vec![narrow_value, bound]);
        replace_pure(cx.context, user, made);
        narrowed = Some(made);
    }
    // Only its state is still read; it passes the state on.
    replace_pure(cx.context, operation, narrowed.unwrap());
    true
}

/// Form the saturating operations the target has from their other spellings, and narrow
/// truncated saturating differences; whether anything changed.
pub fn form_saturating_arithmetic(cx: Cx<'_, '_>, policy: &X86VectorLegalization) -> bool {
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if !cx.context.is_live(operation) {
                continue;
            }
            changed |= form(cx, operation, policy) || narrow(cx, operation, policy);
        }
    }
    changed
}

fn frozen_or_constant(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    value: ValueId,
    ty: &LlvmType,
) -> ValueId {
    if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return value;
    }
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Freeze,
        ty,
        &[value],
        crate::mir::generic::Plain,
    )
}

/// A saturating sum or difference of vectors without an instruction of its own in other vector
/// operations, as LLVM's `expandAddSubSat()`. Non-constant operands are frozen.
pub fn expand_saturating_arithmetic(
    cx: Cx<'_, '_>,
    operation: OperationId,
    policy: &X86VectorLegalization,
) -> ValueId {
    let kind = saturating_kind(cx, operation).expect("a saturating call");
    let ty = cx.value_type(cx.result(operation));
    let (count, bits) = vector(&ty).unwrap();
    let mask = LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(1)),
    };
    let arguments = cx.call_arguments(operation);
    let a = frozen_or_constant(cx, operation, arguments[0], &ty);
    let b = frozen_or_constant(cx, operation, arguments[1], &ty);
    let fields = Fields::new;
    if kind == "usub" {
        if policy.native_minmax("umax", &ty) {
            let maximum = call(cx, operation, "umax", &ty, vec![a, b]);
            return cx.build_value(
                cx.block_of(operation),
                GenericOp::Sub,
                &ty,
                &[maximum, b],
                crate::mir::generic::generic_properties(GenericOp::Sub, fields())
                    .expect("a well-formed record"),
            );
        }
        let difference = cx.build_value(
            cx.block_of(operation),
            GenericOp::Sub,
            &ty,
            &[a, b],
            crate::mir::generic::generic_properties(GenericOp::Sub, fields())
                .expect("a well-formed record"),
        );
        let borrow = cx.build_value(
            cx.block_of(operation),
            GenericOp::Icmp,
            &mask,
            &[a, b],
            crate::mir::generic::generic_properties(GenericOp::Icmp, fields().pred(Predicate::Ugt))
                .expect("a well-formed record"),
        );
        let constant = splat(cx, &ty, 0);
        return cx.build_value(
            cx.block_of(operation),
            GenericOp::Select,
            &ty,
            &[borrow, difference, constant],
            crate::mir::generic::generic_properties(GenericOp::Select, fields())
                .expect("a well-formed record"),
        );
    }
    if kind == "uadd" {
        if policy.native_minmax("umin", &ty) {
            let b_value = Some(b);
            let constant = b_value.and_then(|v| lane_constant(cx, v));
            let inverse = match constant {
                Some(c) => splat(cx, &ty, !c),
                None => {
                    let ones = splat(cx, &ty, -1);
                    cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Xor,
                        &ty,
                        &[b, ones],
                        crate::mir::generic::generic_properties(GenericOp::Xor, fields())
                            .expect("a well-formed record"),
                    )
                }
            };
            let minimum = call(cx, operation, "umin", &ty, vec![a, inverse]);
            return cx.build_value(
                cx.block_of(operation),
                GenericOp::Add,
                &ty,
                &[minimum, b],
                crate::mir::generic::generic_properties(GenericOp::Add, fields())
                    .expect("a well-formed record"),
            );
        }
        let total = cx.build_value(
            cx.block_of(operation),
            GenericOp::Add,
            &ty,
            &[a, b],
            crate::mir::generic::generic_properties(GenericOp::Add, fields())
                .expect("a well-formed record"),
        );
        let carry = cx.build_value(
            cx.block_of(operation),
            GenericOp::Icmp,
            &mask,
            &[a, total],
            crate::mir::generic::generic_properties(GenericOp::Icmp, fields().pred(Predicate::Ugt))
                .expect("a well-formed record"),
        );
        let constant = splat(cx, &ty, -1);
        return cx.build_value(
            cx.block_of(operation),
            GenericOp::Select,
            &ty,
            &[carry, constant, total],
            crate::mir::generic::generic_properties(GenericOp::Select, fields())
                .expect("a well-formed record"),
        );
    }
    let add = kind == "sadd";
    let result = cx.build_value(
        cx.block_of(operation),
        if add { GenericOp::Add } else { GenericOp::Sub },
        &ty,
        &[a, b],
        crate::mir::generic::generic_properties(
            if add { GenericOp::Add } else { GenericOp::Sub },
            fields(),
        )
        .expect("a well-formed record"),
    );
    let below = cx.build_value(
        cx.block_of(operation),
        GenericOp::Icmp,
        &mask,
        &[result, a],
        crate::mir::generic::generic_properties(GenericOp::Icmp, fields().pred(Predicate::Slt))
            .expect("a well-formed record"),
    );
    let constant = splat(cx, &ty, 0);
    let side = cx.build_value(
        cx.block_of(operation),
        GenericOp::Icmp,
        &mask,
        &[b, constant],
        crate::mir::generic::generic_properties(
            GenericOp::Icmp,
            fields().pred(if add { Predicate::Slt } else { Predicate::Sgt }),
        )
        .expect("a well-formed record"),
    );
    let overflow = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &mask,
        &[below, side],
        crate::mir::generic::generic_properties(GenericOp::Xor, fields())
            .expect("a well-formed record"),
    );
    let constant = splat(cx, &ty, bits - 1);
    let sign = cx.build_value(
        cx.block_of(operation),
        GenericOp::Ashr,
        &ty,
        &[result, constant],
        crate::mir::generic::generic_properties(GenericOp::Ashr, fields())
            .expect("a well-formed record"),
    );
    let constant = splat(cx, &ty, BigInt::from(1) << (bits - 1));
    let bound = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &ty,
        &[sign, constant],
        crate::mir::generic::generic_properties(GenericOp::Xor, fields())
            .expect("a well-formed record"),
    );
    cx.build_value(
        cx.block_of(operation),
        GenericOp::Select,
        &ty,
        &[overflow, bound, result],
        crate::mir::generic::generic_properties(GenericOp::Select, fields())
            .expect("a well-formed record"),
    )
}
