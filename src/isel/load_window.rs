//! Reload a contiguous vector window instead of rebuilding its loaded prefix (Python's
//! `isel/load_window.py`).
//!
//! Run after vector/GEP legalization and before selection. InsertElement of a loaded scalar in
//! lane zero of a one-lane shifted vector load can become a load from the scalar's address. The
//! remaining lanes already read consecutive bytes at that state; the scalar's bytes must be
//! unchanged across every intervening explicit state effect. Its byte range is covered by the
//! original reads; some bytes are reread. The replacement's state joins the original vector
//! read, retaining subsequent write ordering.
use super::memory_address::{MemoryAddress, address_difference, disjoint_ranges, memory_address};
use super::rewrite::builder::{Arg, replace_pure};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, OperationId, ValueId, ValueProducer};
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::state::{input_state, join_states, optional_input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use std::collections::HashSet;

/// A load that may go when its value is unread: neither volatile nor atomic.
fn unordered_load<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> bool {
    cx.context.opcode(operation) == GenericOp::Load.id()
        && matches!(
            matchers::generic(cx.context, operation),
            GenericProps::Load(load) if !load.volatile && load.ordering.is_none()
        )
}

fn store_size<X>(cx: &RewriteContext<'_, X>, ty: &LlvmType) -> Option<u64> {
    cx.layout.store_size(&ty.to_llvm()?).ok()
}

/// All state paths back to `before` have only reads or disjoint stores.
fn unchanged<X>(
    cx: &RewriteContext<'_, X>,
    address: &MemoryAddress,
    size: u64,
    before: ValueId,
    after: ValueId,
    block: Option<BlockId>,
) -> bool {
    let mut pending = vec![after];
    let mut seen = HashSet::new();
    while let Some(state) = pending.pop() {
        if state == before || !seen.insert(state) {
            continue;
        }
        let ValueProducer::Operation(owner) = cx.context.value(state).owner else {
            return false;
        };
        if seen.len() > 64 || cx.context.operation(owner).block != block {
            return false;
        }
        if cx.context.opcode(owner) == GenericOp::StateJoin.id() {
            for &operand in cx.context.operation(owner).operands() {
                pending.push(matchers::operand_value(cx.context, operand));
            }
            continue;
        }
        if unordered_load(cx, owner) {
            let Some(previous) = optional_input_state(cx.context, owner) else {
                return false;
            };
            pending.push(previous);
            continue;
        }
        if cx.context.opcode(owner) != GenericOp::Store.id() {
            return false;
        }
        let GenericProps::Store(record) = matchers::generic(cx.context, owner) else {
            return false;
        };
        if record.volatile || record.ordering.is_some() {
            return false;
        }
        let inputs = matchers::data_inputs(cx.context, owner);
        let (value, pointer) = (inputs[0], inputs[1]);
        let written = memory_address(cx, pointer);
        let Some(written_size) = store_size(cx, &cx.value_type(value)) else {
            return false;
        };
        let Some(written) = written else {
            return false;
        };
        if !disjoint_ranges(cx, address, size, &written, written_size) {
            return false;
        }
        pending.push(input_state(cx.context, owner));
    }
    true
}

/// Replace an exclusively used shift plus loaded lane-zero insertion.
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
    let inputs = matchers::data_inputs(cx.context, operation);
    let (shifted, prefix, index) = (inputs[0], inputs[1], inputs[2]);
    if matchers::int_constant(cx.context, index) != Some(&BigInt::from(0))
        || !matchers::matches(cx.context, shifted, &[GenericOp::ShuffleVector])
        || matchers::data_uses(cx.context, shifted).len() != 1
    {
        return false;
    }
    let Some(mask) = matchers::vector_mask(cx.context, shifted) else {
        return false;
    };
    if mask.len() != count || !mask[1..].iter().copied().eq((0..count - 1).map(Some)) {
        return false;
    }
    let packed = cx.input(shifted, 0);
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
    let (Some(before), Some(after)) = (
        optional_input_state(cx.context, scalar_load),
        optional_input_state(cx.context, packed_load),
    ) else {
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
        || !unchanged(cx, &first, size, before, after, block)
    {
        return false;
    }
    let align = match matchers::generic(cx.context, scalar_load) {
        GenericProps::Load(record) if record.align != 0 => record.align as i64,
        _ => 1,
    };
    let load = cx
        .build(GenericOp::Load)
        .before(operation)
        .fresh()
        .ty(&ty)
        .operand(pointer)
        .state(after)
        .fields(Fields::new().align(align))
        .emit()
        .expect("a well-formed load");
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
    replace_pure(cx.context, operation, &Arg::Op(load));
    true
}
