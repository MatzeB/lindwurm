//! Scalar carried updates already materialized for a branch test (Python's
//! `isel/generic_analysis/loop_values.py`).
//!
//! [`is_tested_carried_add`] requires a constant add fed back into the argument it increments and
//! a same-block comparison consumed by the block's branch. It is a syntactic SSA query, not loop
//! or liveness analysis. Reassociation and address matching can retain that update without
//! forcing an otherwise conditional update onto an exit path.
use crate::ir::{OperandOwner, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, LlvmType};
use num_bigint::BigInt;

/// Whether a branch tests a scalar constant update of its carried argument.
pub fn is_tested_carried_add(cx: &Context, value: ValueId) -> bool {
    if !matchers::matches(cx, value, &[GenericOp::Add])
        || !matches!(matchers::value_type(cx, value), LlvmType::Integer(_))
    {
        return false;
    }
    let operation = matchers::defining_op(cx, value).expect("an add");
    let inputs = matchers::data_inputs(cx, operation);
    let (mut left, mut right) = (inputs[0], inputs[1]);
    if matchers::int_constant(cx, right).is_none() {
        std::mem::swap(&mut left, &mut right);
    }
    if !matches!(cx.value(left).owner, ValueProducer::Block(_))
        || matchers::int_constant(cx, right).is_none_or(|c| *c == BigInt::from(0))
    {
        return false;
    }
    let block = cx.operation(operation).block;
    let (mut carried, mut tested) = (false, false);
    for &use_ in cx.value(value).uses() {
        let operand = cx.operand(use_);
        match operand.owner {
            OperandOwner::Edge(edge) => {
                let dest = cx.edge(edge).dest;
                carried |= cx.block(dest).arguments().get(operand.number()) == Some(&left);
            }
            OperandOwner::Operation(user) => {
                if cx.opcode(user) == GenericOp::Icmp.id() && cx.operation(user).block == block {
                    let result = matchers::result_value(cx, user);
                    tested |= cx.value(result).uses().iter().any(|&reader| {
                        matches!(cx.operand(reader).owner, OperandOwner::Operation(br)
                            if cx.opcode(br) == GenericOp::Br.id()
                                && cx.operation(br).block == block)
                    });
                }
            }
        }
        if carried && tested {
            return true;
        }
    }
    false
}
