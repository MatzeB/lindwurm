//! Move generic MIR negations to multiply-add operands that absorb them (Python's
//! `isel/fma_negation.py`).
//!
//! Targets with signed fused multiply-add forms request this when forming an FMA. The operands
//! of `llvm.fma` absorb them as those of `llvm.fmuladd` do: a sign flip is exact, so the single
//! rounding stays the same. Multiplication and lane splats commute with sign flips; other uses
//! keep the original negation. No reassociation of floating-point arithmetic is involved.
//!
//! For example, a negated factor of a product that only feeds a multiply-add moves behind the
//! product, onto the multiply-add's operand, and from there into the signs of the fused
//! operation (`g.fma`), which x86 selection turns into `vfnmadd` instead of `vxorpd` and
//! `vfmadd`. Were the product also stored, the negation would stay where it is: the stored
//! product needs its sign.
use super::rewrite::{RewriteContext, matchers};
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::generic::{FMA, GenericProps};
use crate::mir::{GenericOp, OperationProperties};

/// The opcodes that negate: `g.fneg` and those of `lowered` (x86's `FloatNeg`).
fn is_negation(context: &crate::mir::Context, value: ValueId, lowered: &[crate::ir::OpId]) -> bool {
    matchers::defining_op(context, value).is_some_and(|op| {
        let opcode = context.opcode(op);
        opcode == GenericOp::Fneg.id() || lowered.contains(&opcode)
    })
}

/// The fused operation's operands without their explicit negations, and the signs those make
/// (Python's `fma_operands`).
pub fn fma_operands(
    context: &crate::mir::Context,
    arguments: [ValueId; 3],
    lowered: &[crate::ir::OpId],
) -> ([ValueId; 3], FMA) {
    let [a, b, c] = arguments;
    let negated = |value| is_negation(context, value, lowered);
    let (neg_a, neg_b, neg_c) = (negated(a), negated(b), negated(c));
    let strip = |value, negated: bool| {
        if negated {
            matchers::input_value(context, value, 0)
        } else {
            value
        }
    };
    (
        [strip(a, neg_a), strip(b, neg_b), strip(c, neg_c)],
        FMA {
            negate_product: neg_a != neg_b,
            negate_addend: neg_c,
            ..FMA::new()
        },
    )
}

/// The operation using a value and the operand's position.
fn user_of<X>(
    cx: &RewriteContext<'_, X>,
    use_: crate::ir::OperandId,
) -> Option<(OperationId, usize)> {
    let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
        return None;
    };
    Some((user, cx.context.operand(use_).number()))
}

fn is_fmuladd_operand<X>(cx: &RewriteContext<'_, X>, user: OperationId, index: usize) -> bool {
    if index > 2 {
        return false;
    }
    let opcode = cx.context.opcode(user);
    opcode == GenericOp::Fma.id()
        || (opcode == GenericOp::BuiltinCall.id()
            && cx.callee_name(user).is_some_and(|name| {
                name.starts_with("llvm.fmuladd.") || name.starts_with("llvm.fma.")
            }))
}

/// The shuffle that makes a lane splat of the value inserted by `insert`.
fn splat_of<X>(
    cx: &RewriteContext<'_, X>,
    insert: OperationId,
    index: usize,
) -> Option<OperationId> {
    if cx.context.opcode(insert) != GenericOp::InsertElement.id() || index != 1 {
        return None;
    }
    let operands = cx.context.operation(insert).operands().to_vec();
    let result = cx.result(insert);
    if !matchers::is_undef_or_poison(cx.context, matchers::operand_value(cx.context, operands[0]))
        || matchers::int_constant(cx.context, matchers::operand_value(cx.context, operands[2]))
            != Some(&num_bigint::BigInt::from(0))
        || cx.context.value(result).uses().len() != 1
    {
        return None;
    }
    let (shuffle, number) = user_of(cx, cx.context.value(result).uses()[0])?;
    if cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id() || number != 0 {
        return None;
    }
    let second = matchers::operand_value(cx.context, cx.context.operation(shuffle).operands()[1]);
    let mask = matchers::vector_mask(cx.context, cx.result(shuffle))?;
    (matchers::is_undef_or_poison(cx.context, second) && mask.iter().all(|&lane| lane == Some(0)))
        .then_some(shuffle)
}

/// Every use must lead to a fused multiply-add operand, without phi cycles.
fn absorbed<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    let mut pending = vec![value];
    let mut visited = HashSet::default();
    while let Some(current) = pending.pop() {
        if !visited.insert(current) {
            continue;
        }
        for &use_ in cx.context.value(current).uses() {
            let Some((user, index)) = user_of(cx, use_) else {
                return false;
            };
            if is_fmuladd_operand(cx, user, index) {
                continue;
            }
            if cx.context.opcode(user) == GenericOp::Fmul.id() {
                pending.push(cx.result(user));
            } else if let Some(shuffle) = splat_of(cx, user, index) {
                pending.push(cx.result(shuffle));
            } else {
                return false;
            }
        }
    }
    true
}

fn set_generic(context: &mut crate::mir::Context, operation: OperationId, generic: GenericProps) {
    context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .set_generic(generic);
}

fn fma_record(context: &crate::mir::Context, operation: OperationId) -> FMA {
    match matchers::generic(context, operation) {
        GenericProps::FMA(record) => record.clone(),
        _ => FMA {
            negate_product: false,
            negate_addend: false,
            ..FMA::new()
        },
    }
}

/// Negate the result of `operation`: the fused operations that read it flip their signs, and the
/// other users read a new negation, which is returned (Python's `_negate_result`).
fn negate_result<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> Option<OperationId> {
    let result = cx.result(operation);
    let mut remaining = Vec::new();
    for use_ in cx.context.value(result).uses().to_vec() {
        let fused = match cx.context.operand(use_).owner {
            OperandOwner::Operation(user) if cx.context.opcode(user) == GenericOp::Fma.id() => user,
            _ => {
                remaining.push(use_);
                continue;
            }
        };
        let mut record = fma_record(cx.context, fused);
        if cx.context.operand(use_).number() < 2 {
            record.negate_product = !record.negate_product;
        } else {
            record.negate_addend = !record.negate_addend;
        }
        set_generic(cx.context, fused, GenericProps::FMA(record));
    }
    if remaining.is_empty() {
        return None;
    }
    // The product might overflow or become NaN even when the original FNeg's input satisfied its
    // nnan/ninf promises.
    let ty = cx.value_type(result);
    let block = cx.block_of(operation);
    let replacement = crate::isel::generic_build::build(
        cx.context,
        block,
        GenericOp::Fneg,
        &[result],
        crate::mir::generic::FNeg::new(),
    );
    let negated = cx.context.add_result(
        replacement,
        crate::isel::generic_build::ResultType::result_type(&ty),
    );
    for use_ in remaining {
        cx.context.set_operand(use_, Some(negated));
    }
    Some(replacement)
}

/// The negations among `arguments` and what they reach through products and lane splats, in the
/// order they are found (Python's `_reachable_negations`).
fn reachable_negations<X>(
    cx: &RewriteContext<'_, X>,
    arguments: &[ValueId],
    lowered: &[crate::ir::OpId],
) -> Vec<OperationId> {
    let mut pending = arguments.to_vec();
    let mut seen = HashSet::default();
    let mut candidates = Vec::new();
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        let Some(operation) = matchers::defining_op(cx.context, value) else {
            continue;
        };
        let opcode = cx.context.opcode(operation);
        if opcode == GenericOp::Fneg.id() || lowered.contains(&opcode) {
            candidates.push(operation);
        } else if opcode == GenericOp::Fmul.id() {
            pending.extend(matchers::data_inputs(cx.context, operation));
        } else if opcode == GenericOp::ShuffleVector.id() {
            let first =
                matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
            if let Some(insert) = matchers::defining_op(cx.context, first)
                && splat_of(cx, insert, 1) == Some(operation)
            {
                pending.push(matchers::operand_value(
                    cx.context,
                    cx.context.operation(insert).operands()[1],
                ));
            }
        }
    }
    candidates.reverse();
    candidates
}

/// Push signs reachable from an FMA, keeping other observed values intact (Python's
/// `push_fma_negations`).
pub fn push_fma_negations<X>(
    cx: &mut RewriteContext<'_, X>,
    arguments: &[ValueId],
    lowered: &[crate::ir::OpId],
) -> bool {
    let mut worklist = reachable_negations(cx, arguments, lowered);
    let mut changed = false;
    while let Some(negation) = worklist.pop() {
        let source =
            matchers::operand_value(cx.context, cx.context.operation(negation).operands()[0]);
        let result = cx.result(negation);
        for use_ in cx.context.value(result).uses().to_vec() {
            let Some((user, index)) = user_of(cx, use_) else {
                continue;
            };
            let target = if cx.context.opcode(user) == GenericOp::Fmul.id()
                && absorbed(cx, cx.result(user))
            {
                user
            } else if let Some(shuffle) =
                splat_of(cx, user, index).filter(|&s| absorbed(cx, cx.result(s)))
            {
                shuffle
            } else {
                continue;
            };
            cx.context.set_operand(use_, Some(source));
            changed = true;
            if let Some(replacement) = negate_result(cx, target) {
                worklist.push(replacement);
            }
        }
        if cx.context.value(result).uses().is_empty() {
            cx.context.invalidate_operation(negation);
        }
    }
    changed
}

/// Fold operand negations into the signs of an existing fused operation (Python's
/// `fold_fma_negations`).
pub fn fold_fma_negations<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lowered: &[crate::ir::OpId],
) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let changed = push_fma_negations(cx, &inputs, lowered);
    let operands = cx.context.operation(operation).operands().to_vec();
    let arguments: [ValueId; 3] =
        std::array::from_fn(|i| matchers::operand_value(cx.context, operands[i]));
    let (values, signs) = fma_operands(cx.context, arguments, lowered);
    if arguments == values {
        return changed;
    }
    let record = fma_record(cx.context, operation);
    set_generic(
        cx.context,
        operation,
        GenericProps::FMA(FMA {
            negate_product: record.negate_product != signs.negate_product,
            negate_addend: record.negate_addend != signs.negate_addend,
            ..record
        }),
    );
    for (&operand, &value) in operands.iter().zip(&values) {
        cx.context.set_operand(operand, Some(value));
    }
    for (&argument, &value) in arguments.iter().zip(&values) {
        if argument != value
            && cx.context.value(argument).uses().is_empty()
            && let Some(definition) = matchers::defining_op(cx.context, argument)
        {
            let opcode = cx.context.opcode(definition);
            if opcode == GenericOp::Fneg.id() || lowered.contains(&opcode) {
                cx.context.invalidate_operation(definition);
            }
        }
    }
    true
}
