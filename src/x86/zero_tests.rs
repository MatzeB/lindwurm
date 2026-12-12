//! Whole-vector zero tests in one form, before vector legalization (Python's
//! `x86/isel/zero_tests.py`).
//!
//! With SSE4.1, every test whether all bits of a vector are zero becomes
//! `icmp eq/ne (llvm.vector.reduce.or X), 0`, X an integer vector of a multiple of 128 bits;
//! instruction selection makes that a `ptest` of X. The forms are the or of all lanes (by the
//! reduction or a tree of shuffles), a vector bitcast to one wide integer compared with zero or
//! with another such bitcast, a compare of two vectors reduced to whether any lane differs or all
//! are equal, and any other mask made of compares reduced to whether any lane is set. With SSE2
//! alone, a vector bitcast to one wide integer and compared with zero or another such bitcast
//! becomes the lanes' equality mask compared with all ones.
use super::features::{FeatureSSE2, FeatureSSE41, Features};
use super::vector_policy::{element_bits, lane_only};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::build_constant;
use crate::isel::rewrite::builder::{Const, replace_pure};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::isel::vector_intrinsics::builtin_with;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

const PURE: [GenericOp; 7] = [
    GenericOp::Icmp,
    GenericOp::Bitcast,
    GenericOp::ShuffleVector,
    GenericOp::ExtractElement,
    GenericOp::Or,
    GenericOp::And,
    GenericOp::Freeze,
];

fn vector(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector {
            count,
            scalable: false,
            element,
        } => Some((*count, element)),
        _ => None,
    }
}

fn safe_bits(ty: &LlvmType) -> Option<u64> {
    let (count, element) = vector(ty)?;
    if lane_only(ty)
        || !matches!(
            element,
            LlvmType::Float
                | LlvmType::Double
                | LlvmType::Integer(8 | 16 | 32 | 64)
                | LlvmType::Pointer { address_space: 0 }
        )
    {
        return None;
    }
    Some(u64::from(element_bits(ty)) * count)
}

/// Whether a vector of `ty` fills whole XMM registers, with lanes of integers (or any element
/// `element_bits()` takes, unless `integer`).
fn whole(ty: &LlvmType, integer: bool) -> bool {
    let Some((_, element)) = vector(ty) else {
        return false;
    };
    if integer && !matches!(element, LlvmType::Integer(bits) if bits % 8 == 0) {
        return false;
    }
    safe_bits(ty).is_some_and(|b| b % 128 == 0)
}

fn is_zero(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
    if matchers::is_zeroinitializer(cx.context, value) {
        return true;
    }
    matchers::matches(cx.context, value, &[GenericOp::Constant])
        && matchers::splat_int(cx.context, value).is_some_and(|n| n == BigInt::from(0))
}

/// `("or" | "and", vector)` if `extract` takes lane 0 of the or (and) of all lanes of `vector`,
/// each step a shuffle that moves the upper half of the lanes still counted onto the lower half.
fn shuffle_tree(
    cx: &RewriteContext<'_, ()>,
    extract: OperationId,
) -> Option<(&'static str, ValueId)> {
    let inputs = matchers::data_inputs(cx.context, extract);
    let (mut vector_value, index) = (inputs[0], inputs[1]);
    let ty = cx.value_type(vector_value);
    let (lanes, _) = vector(&ty)?;
    if matchers::int_constant(cx.context, index) != Some(&BigInt::from(0))
        || lanes < 2
        || lanes & (lanes - 1) != 0
    {
        return None;
    }
    let mut kind: Option<&'static str> = None;
    let mut half = 1u64;
    while half < lanes {
        if !matchers::matches(cx.context, vector_value, &[GenericOp::Or, GenericOp::And]) {
            return None;
        }
        let step = matchers::defining_op(cx.context, vector_value)?;
        let name = if cx.context.opcode(step) == GenericOp::Or.id() {
            "or"
        } else {
            "and"
        };
        if kind.is_some_and(|k| k != name) {
            return None;
        }
        kind = Some(name);
        let operands = matchers::data_inputs(cx.context, step);
        let mut found = None;
        for (shuffled, other) in [(operands[0], operands[1]), (operands[1], operands[0])] {
            if !matchers::matches(cx.context, shuffled, &[GenericOp::ShuffleVector]) {
                continue;
            }
            let mask = matchers::vector_mask(cx.context, shuffled);
            if cx.input(shuffled, 0) == other
                && cx.value_type(shuffled) == ty
                && mask.is_some_and(|m| (0..half as usize).all(|n| m[n] == Some(n + half as usize)))
            {
                found = Some(other);
                break;
            }
        }
        vector_value = found?;
        half *= 2;
    }
    kind.map(|k| (k, vector_value))
}

/// `(kind, vector, is_call)` if `value` is the or/and reduction of the lanes of `vector`.
fn reduction(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<(&'static str, ValueId, bool)> {
    if matchers::matches(cx.context, value, &[GenericOp::BuiltinCall]) {
        let call = matchers::defining_op(cx.context, value)?;
        let name = cx.callee_name(call).unwrap_or_default();
        for kind in ["or", "and"] {
            if name.starts_with(&format!("llvm.vector.reduce.{kind}.")) {
                let arguments = cx.call_arguments(call);
                if arguments.len() == 1 {
                    return Some((kind, arguments[0], true));
                }
            }
        }
        return None;
    }
    if matchers::matches(cx.context, value, &[GenericOp::ExtractElement]) {
        let (kind, vector) = shuffle_tree(cx, matchers::defining_op(cx.context, value)?)?;
        return Some((kind, vector, false));
    }
    None
}

/// `(a, b, differs)` if `mask` is `icmp ne a, b` (`differs`) or `icmp eq a, b` of vectors that
/// fill whole registers, looking through a `freeze` that nothing else reads.
fn compare(cx: &RewriteContext<'_, ()>, mut mask: ValueId) -> Option<(ValueId, ValueId, bool)> {
    if matchers::matches(cx.context, mask, &[GenericOp::Freeze])
        && cx.context.value(mask).uses().len() == 1
    {
        mask = cx.input(mask, 0);
    }
    if !matchers::matches(cx.context, mask, &[GenericOp::Icmp]) {
        return None;
    }
    let op = matchers::defining_op(cx.context, mask)?;
    let GenericProps::Compare(record) = matchers::generic(cx.context, op) else {
        return None;
    };
    if !matches!(record.pred, Predicate::Eq | Predicate::Ne) {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, op);
    whole(&cx.value_type(inputs[0]), true).then_some((
        inputs[0],
        inputs[1],
        record.pred == Predicate::Ne,
    ))
}

#[derive(Clone, Copy, PartialEq)]
enum Question {
    Any,
    All,
    None,
    NotAll,
}

/// The lane width of a compare that `mask` is made of through `or`, `and`, `xor`, `select` and
/// `freeze`.
fn mask_bits(cx: &RewriteContext<'_, ()>, mask: ValueId, depth: u32) -> Option<u32> {
    let operation = matchers::defining_op(cx.context, mask)?;
    if depth > 8 {
        return None;
    }
    let opcode = cx.context.opcode(operation);
    if opcode == GenericOp::Icmp.id() {
        let ty = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
        vector(&ty)?;
        return safe_bits(&ty).map(|_| element_bits(&ty));
    }
    if ![
        GenericOp::Or,
        GenericOp::And,
        GenericOp::Xor,
        GenericOp::Select,
        GenericOp::Freeze,
    ]
    .iter()
    .any(|o| o.id() == opcode)
    {
        return None;
    }
    for value in matchers::data_inputs(cx.context, operation) {
        if cx.value_type(value) == cx.value_type(mask)
            && let Some(bits) = mask_bits(cx, value, depth + 1)
        {
            return Some(bits);
        }
    }
    None
}

type Test = (ValueId, Option<ValueId>, bool);

fn mask_test(cx: &RewriteContext<'_, ()>, mask: ValueId, question: Question) -> Option<Test> {
    let Some((a, b, differs)) = compare(cx, mask) else {
        // Any other mask whose lanes are a compare's: whether any lane is set is whether its
        // integer lanes are nonzero.
        if !matches!(question, Question::Any | Question::None) {
            return None;
        }
        let ty = cx.value_type(mask);
        let bits = mask_bits(cx, mask, 0)?;
        let (count, _) = vector(&ty)?;
        if u64::from(bits) * count % 128 != 0 {
            return None;
        }
        return Some((mask, None, question == Question::None));
    };
    let zero = match (question, differs) {
        (Question::Any, true) => false,
        (Question::All, false) => true,
        (Question::None, true) => true,
        (Question::NotAll, false) => false,
        _ => return None,
    };
    Some((a, Some(b), zero))
}

fn compare_record(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<Predicate> {
    match matchers::generic(cx.context, operation) {
        GenericProps::Compare(c) => Some(c.pred),
        _ => None,
    }
}

/// Whether `compare` compares lanes, as `_mm_cmpeq_epi32()` of vectors bitcast from `<2 x i64>`
/// does, rather than whole values.
fn lanewise(cx: &RewriteContext<'_, ()>, compare: OperationId) -> bool {
    let result = cx.context.operation(compare).results()[0];
    matches!(cx.value_type(result), LlvmType::Vector { .. })
}

/// `(a, b, zero)` if `operation` compares a vector of whole registers bitcast to one integer
/// with zero or with another vector of its type bitcast alike.
fn bitcast_test(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<Test> {
    if cx.context.opcode(operation) != GenericOp::Icmp.id() || lanewise(cx, operation) {
        return None;
    }
    let predicate = compare_record(cx, operation)?;
    if !matches!(predicate, Predicate::Eq | Predicate::Ne) {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
    if matchers::int_constant(cx.context, lhs).is_some() {
        std::mem::swap(&mut lhs, &mut rhs);
    }
    if !matchers::matches(cx.context, lhs, &[GenericOp::Bitcast]) {
        return None;
    }
    let source = cx.input(lhs, 0);
    let ty = cx.value_type(source);
    let (_, element) = vector(&ty)?;
    if *element == LlvmType::Integer(1) || !whole(&ty, false) {
        return None;
    }
    let equal = predicate == Predicate::Eq;
    if matchers::int_constant(cx.context, rhs) == Some(&BigInt::from(0)) {
        return Some((source, None, equal));
    }
    if matchers::matches(cx.context, rhs, &[GenericOp::Bitcast])
        && cx.value_type(cx.input(rhs, 0)) == ty
    {
        return Some((source, Some(cx.input(rhs, 0)), equal));
    }
    None
}

/// `(a, b, zero)` if `operation` tests whether `a ^ b` (just `a` where `b` is none) is all zero
/// bits (`zero`) or not, and is not in the canonical form already.
fn zero_test(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<Test> {
    if cx.context.opcode(operation) == GenericOp::Icmp.id() {
        let predicate = compare_record(cx, operation)?;
        if !matches!(predicate, Predicate::Eq | Predicate::Ne) || lanewise(cx, operation) {
            return None;
        }
        let equal = predicate == Predicate::Eq;
        let inputs = matchers::data_inputs(cx.context, operation);
        let (mut lhs, mut rhs) = (inputs[0], inputs[1]);
        if matchers::int_constant(cx.context, lhs).is_some() {
            std::mem::swap(&mut lhs, &mut rhs);
        }
        let constant = matchers::int_constant(cx.context, rhs).cloned();
        if let Some((kind, vector_value, is_call)) = reduction(cx, lhs) {
            if kind == "or"
                && constant == Some(BigInt::from(0))
                && whole(&cx.value_type(vector_value), true)
            {
                return if is_call {
                    None
                } else {
                    Some((vector_value, None, equal))
                };
            }
            return None;
        }
        if !matchers::matches(cx.context, lhs, &[GenericOp::Bitcast]) {
            return None;
        }
        let source = cx.input(lhs, 0);
        let ty = cx.value_type(source);
        let (_, element) = vector(&ty)?;
        if *element == LlvmType::Integer(1) {
            if matchers::data_uses(cx.context, lhs).len() > 1 {
                // Another user needs the mask's bits, as `cttz` finding the first lane does: the
                // test is one more instruction on the mask, which a `ptest` would compute a second
                // time.
                return None;
            }
            let question = if constant == Some(BigInt::from(0)) {
                if equal { Question::None } else { Question::Any }
            } else if constant == Some(BigInt::from(-1)) {
                if equal {
                    Question::All
                } else {
                    Question::NotAll
                }
            } else {
                return None;
            };
            return mask_test(cx, source, question);
        }
        return bitcast_test(cx, operation);
    }
    let results = cx.context.operation(operation).results();
    if ![GenericOp::BuiltinCall, GenericOp::ExtractElement]
        .iter()
        .any(|o| o.id() == cx.context.opcode(operation))
        || results.is_empty()
        || cx.context.value(results[0]).ty == Type::State
        || cx.value_type(results[0]) != LlvmType::Integer(1)
    {
        return None;
    }
    let (kind, mask, _) = reduction(cx, results[0])?;
    mask_test(
        cx,
        mask,
        if kind == "or" {
            Question::Any
        } else {
            Question::All
        },
    )
}

/// `xor` pairs `value` ors together; a leaf that is no `xor` is paired with none (zero).
fn xor_leaves(cx: &RewriteContext<'_, ()>, value: ValueId) -> Vec<(ValueId, Option<ValueId>)> {
    if matchers::matches(cx.context, value, &[GenericOp::Or]) {
        let inputs = matchers::data_inputs(
            cx.context,
            matchers::defining_op(cx.context, value).unwrap(),
        );
        let mut leaves = xor_leaves(cx, inputs[0]);
        leaves.extend(xor_leaves(cx, inputs[1]));
        return leaves;
    }
    if matchers::matches(cx.context, value, &[GenericOp::Xor]) {
        let inputs = matchers::data_inputs(
            cx.context,
            matchers::defining_op(cx.context, value).unwrap(),
        );
        return vec![(inputs[0], Some(inputs[1]))];
    }
    vec![(value, None)]
}

fn byte_lanes(cx: Cx<'_, '_>, anchor: OperationId, value: ValueId) -> ValueId {
    let ty = cx.value_type(value);
    let (count, _) = vector(&ty).unwrap();
    let lanes = LlvmType::Vector {
        count: u64::from(element_bits(&ty)) * count / 8,
        scalable: false,
        element: Box::new(LlvmType::Integer(8)),
    };
    if ty == lanes {
        return value;
    }
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Bitcast,
        &lanes,
        &[value],
        crate::mir::generic::Cast::new(),
    )
}

/// Pure operations among `pending` that nothing reads any more, and so on up their inputs.
fn remove_unused(cx: Cx<'_, '_>, mut pending: Vec<ValueId>) {
    while let Some(value) = pending.pop() {
        let Some(operation) = matchers::defining_op(cx.context, value) else {
            continue;
        };
        if !cx.context.is_live(operation)
            || !PURE.iter().any(|o| o.id() == cx.context.opcode(operation))
            || cx
                .context
                .operation(operation)
                .results()
                .iter()
                .any(|&r| !cx.context.value(r).uses().is_empty())
        {
            continue;
        }
        pending.extend(matchers::data_inputs(cx.context, operation));
        cx.context.invalidate_operation(operation);
    }
}

fn arg_type(cx: &RewriteContext<'_, ()>, arg: &ValueId) -> LlvmType {
    cx.value_type(*arg)
}

/// Test whether all lanes are equal, by the `and` of the pairs' byte equality masks bitcast to an
/// integer and compared with all ones.
fn rewrite_as_mask(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    a: ValueId,
    b: Option<ValueId>,
    zero: bool,
) {
    let pairs = match b {
        Some(b) => vec![(a, Some(b))],
        None => xor_leaves(cx, a),
    };
    let mut masks: Vec<ValueId> = Vec::new();
    for (first, second) in pairs {
        let first = byte_lanes(cx, anchor, first);
        let ty = arg_type(cx, &first);
        let second = match second {
            Some(s) => byte_lanes(cx, anchor, s),
            None => build_constant(
                cx.context,
                cx.function,
                &Const::Text(ty.clone(), "zeroinitializer".into()),
            ),
        };
        let (count, _) = vector(&ty).unwrap();
        let mask_type = LlvmType::Vector {
            count,
            scalable: false,
            element: Box::new(LlvmType::Integer(1)),
        };
        masks.push(cx.build_value(
            cx.block_of(anchor),
            GenericOp::Icmp,
            &mask_type,
            &[first, second],
            crate::mir::generic::Compare::new(Predicate::Eq),
        ));
    }
    let mut mask = masks[0];
    for &other in &masks[1..] {
        let ty = cx.value_type(mask);
        mask = cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &ty,
            &[mask, other],
            crate::mir::generic::BinOp::new(),
        );
    }
    let (count, _) = vector(&cx.value_type(mask)).unwrap();
    let bits = LlvmType::Integer(count as u32);
    let cast = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Bitcast,
        &bits,
        &[mask],
        crate::mir::generic::Cast::new(),
    );
    let predicate = if zero { Predicate::Eq } else { Predicate::Ne };
    let constant = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(count as u32),
        -1,
    );
    let test = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[cast, constant],
        crate::mir::generic::Compare::new(predicate),
    );
    let inputs = matchers::data_inputs(cx.context, anchor);
    replace_pure(cx.context, anchor, test);
    remove_unused(cx, inputs);
}

/// `value` as a vector of integer lanes, bitcast to i64 lanes if it has others; a mask
/// sign-extended to its compare's lanes.
fn integer_lanes(cx: Cx<'_, '_>, anchor: OperationId, value: ValueId) -> ValueId {
    let ty = cx.value_type(value);
    let (count, element) = vector(&ty).unwrap();
    if *element == LlvmType::Integer(1) {
        let bits = mask_bits(cx, value, 0).expect("a compare mask");
        let lanes = LlvmType::Vector {
            count,
            scalable: false,
            element: Box::new(LlvmType::Integer(bits)),
        };
        let made = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Sext,
            &lanes,
            &[value],
            crate::mir::generic::Cast::new(),
        );
        return made;
    }
    if matches!(element, LlvmType::Integer(_)) {
        return value;
    }
    let lanes = LlvmType::Vector {
        count: u64::from(element_bits(&ty)) * count / 64,
        scalable: false,
        element: Box::new(LlvmType::Integer(64)),
    };

    cx.build_value(
        cx.block_of(anchor),
        GenericOp::Bitcast,
        &lanes,
        &[value],
        crate::mir::generic::Cast::new(),
    )
}

fn rewrite(cx: Cx<'_, '_>, anchor: OperationId, a: ValueId, b: Option<ValueId>, zero: bool) {
    let (mut a, mut b) = (a, b);
    if let Some(second) = b
        && is_zero(cx, a)
    {
        a = second;
        b = None;
    }
    if let Some(second) = b
        && !is_zero(cx, second)
    {
        a = integer_lanes(cx, anchor, a);
        let second = integer_lanes(cx, anchor, second);
        let ty = cx.value_type(a);
        let x = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Xor,
            &ty,
            &[a, second],
            crate::mir::generic::BinOp::new(),
        );
        a = x;
    }
    a = integer_lanes(cx, anchor, a);
    let ty = cx.value_type(a);
    let (count, element) = vector(&ty).unwrap();
    let LlvmType::Integer(bits) = *element else {
        panic!("integer lanes")
    };
    let reduce = builtin_with(
        cx,
        anchor,
        &format!("llvm.vector.reduce.or.v{count}i{bits}"),
        &LlvmType::Integer(bits),
        vec![a],
        true,
    );
    let predicate = if zero { Predicate::Eq } else { Predicate::Ne };
    let constant = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(bits),
        0,
    );
    let test = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[reduce, constant],
        crate::mir::generic::Compare::new(predicate),
    );
    let inputs = matchers::data_inputs(cx.context, anchor);
    replace_pure(cx.context, anchor, test);
    remove_unused(cx, inputs);
}

/// The zero-test rule `features` allow: all forms with SSE4.1, bitcast compares as equality masks
/// with SSE2 alone, none without.
pub fn zero_test_rules(features: &Features) -> Vec<RewriteRule<()>> {
    if features.contains(FeatureSSE41) {
        return vec![
            RewriteRule::new("R_ZERO_TESTS", |cx, op| {
                let Some((a, b, zero)) = zero_test(cx, op) else {
                    return false;
                };
                rewrite(cx, op, a, b, zero);
                true
            })
            .on_operations(&[
                GenericOp::Icmp,
                GenericOp::BuiltinCall,
                GenericOp::ExtractElement,
            ]),
        ];
    }
    if features.contains(FeatureSSE2) {
        return vec![
            RewriteRule::new("R_BITCAST_TESTS", |cx, op| {
                let Some((a, b, zero)) = bitcast_test(cx, op) else {
                    return false;
                };
                rewrite_as_mask(cx, op, a, b, zero);
                true
            })
            .on_operations(&[GenericOp::Icmp]),
        ];
    }
    Vec::new()
}
