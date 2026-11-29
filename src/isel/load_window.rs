//! Reload a contiguous vector window instead of rebuilding its loaded prefix (Python's
//! `isel/load_window.py`).
//!
//! Run after vector/GEP legalization and before selection. InsertElement of a loaded scalar in
//! lane zero of a one-lane shifted vector load, or a shuffle of an inserted scalar and the
//! vector load, can become a load from the scalar's address. The
//! remaining lanes already read consecutive bytes at that state; the scalar's bytes must be
//! unchanged across every intervening explicit state effect. Its byte range is covered by the
//! original reads; some bytes are reread. The replacement's state joins the original vector
//! read, retaining subsequent write ordering.
use super::memory_disambiguate::{
    address_difference, load_unchanged_at, memory_address, store_size, unordered_load,
};
use super::rewrite::builder::replace_pure;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::GenericProps;
use crate::mir::state::{join_states, optional_input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

/// The scalar prefix and consecutive packed input of either spelling.
fn window_inputs<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
    lanes: usize,
) -> Option<(ValueId, ValueId)> {
    let inputs = matchers::data_inputs(cx.context, operation);
    if cx.context.opcode(operation) == GenericOp::InsertElement.id() {
        let (shifted, prefix, index) = (inputs[0], inputs[1], inputs[2]);
        if matchers::int_constant(cx.context, index) != Some(&BigInt::from(0))
            || !matchers::matches(cx.context, shifted, &[GenericOp::ShuffleVector])
            || matchers::data_uses(cx.context, shifted).len() != 1
        {
            return None;
        }
        let mask = matchers::vector_mask(cx.context, shifted)?;
        if mask.len() != lanes || !mask[1..].iter().copied().eq((0..lanes - 1).map(Some)) {
            return None;
        }
        return Some((prefix, cx.input(shifted, 0)));
    }
    let (inserted, packed) = (inputs[0], inputs[1]);
    if !matchers::matches(cx.context, inserted, &[GenericOp::InsertElement]) {
        return None;
    }
    let mask = matchers::vector_mask(cx.context, cx.result(operation))?;
    let wanted = std::iter::once(0).chain(lanes..2 * lanes - 1).map(Some);
    if mask.len() != lanes
        || !mask.iter().copied().eq(wanted)
        || matchers::int_constant(cx.context, cx.input(inserted, 2)) != Some(&BigInt::from(0))
    {
        return None;
    }
    Some((cx.input(inserted, 1), packed))
}

/// Replace a shifted packed input with a loaded lane-zero prefix.
pub fn rewrite_load_window<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &ty
    else {
        return false;
    };
    let (count, element) = (*count as usize, (**element).clone());
    if count < 2
        || !matches!(
            element,
            LlvmType::Float | LlvmType::Double | LlvmType::Integer(8 | 16 | 32 | 64)
        )
    {
        return false;
    }
    let Some((prefix, packed)) = window_inputs(cx, operation, count) else {
        return false;
    };
    let (Some(scalar_load), Some(packed_load)) = (
        matchers::defining_op(cx.context, prefix),
        matchers::defining_op(cx.context, packed),
    ) else {
        return false;
    };
    let block = cx.context.operation(operation).block;
    if !unordered_load(cx, scalar_load)
        || !unordered_load(cx, packed_load)
        || cx.context.operation(scalar_load).block != block
        || cx.context.operation(packed_load).block != block
        || cx.value_type(prefix) != element
        || cx.value_type(packed) != ty
    {
        return false;
    }
    let Some(after) = optional_input_state(cx.context, packed_load) else {
        return false;
    };
    let pointer = matchers::data_inputs(cx.context, scalar_load)[0];
    let first = memory_address(cx, pointer);
    let second = memory_address(cx, matchers::data_inputs(cx.context, packed_load)[0]);
    let size = store_size(cx, &element).expect("the size of a scalar lane");
    let (Some(first), Some(second)) = (first, second) else {
        return false;
    };
    if address_difference(cx, &first, &second) != Some(BigInt::from(size))
        || !load_unchanged_at(cx, scalar_load, after)
    {
        return false;
    }
    let align = match matchers::generic(cx.context, scalar_load) {
        GenericProps::Load(record) if record.align != 0 => record.align,
        _ => 1,
    };
    let at = cx.block_of(operation);
    let load = crate::isel::generic_build::build_threaded(
        cx.context,
        at,
        GenericOp::Load,
        Some(crate::isel::generic_build::ResultType::result_type(&ty)),
        &[pointer],
        Some(after),
        crate::mir::generic::Load {
            align,
            ..crate::mir::generic::Load::new()
        },
    );
    let output = state_result(cx.context, load);
    let original = state_result(cx.context, packed_load);
    let users = cx.context.value(original).uses().to_vec();
    let joined = join_states(
        cx.context,
        block.expect("a placed operation"),
        &[original, output],
        None,
    );
    for user in users {
        cx.context.set_operand(user, Some(joined));
    }
    let replacement_value = crate::isel::rewrite::matchers::result_value(cx.context, load);
    replace_pure(cx.context, operation, replacement_value);
    true
}
