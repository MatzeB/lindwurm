//! Merge adjacent constant stores in unscheduled generic MIR (Python's `isel/store_merging.py`).
//!
//! Run after GEP/constant-expression expansion and before scalar legalization. Only a direct,
//! exclusively used state edge between stores in the same block can be contracted. This preserves
//! read forks, joins, traps and observations of either store. The target supplies the maximum
//! access size; only little endian layouts and equal power-of-two halves are supported.
use super::rewrite::builder::{Arg, Const};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

/// Split constant PtrAdd offsets where index arithmetic cannot wrap narrowly.
pub fn base_offset<X>(cx: &RewriteContext<'_, X>, mut pointer: ValueId) -> (ValueId, BigInt) {
    let mut offset = BigInt::from(0);
    let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
        return (pointer, offset);
    };
    // Adding offsets across a narrow index wrap needs further reasoning.
    if cx.layout.index_size_bits(address_space).ok()
        != cx.layout.pointer_size_bits(address_space).ok()
    {
        return (pointer, offset);
    }
    while matchers::matches(cx.context, pointer, &[GenericOp::PtrAdd]) {
        let producer = matchers::defining_op(cx.context, pointer).expect("a ptr_add");
        let inputs = matchers::data_inputs(cx.context, producer);
        let Some(value) = matchers::int_constant(cx.context, inputs[1]) else {
            break;
        };
        offset += value;
        pointer = inputs[0];
    }
    (pointer, offset)
}

struct Mergeable {
    base: ValueId,
    offset: BigInt,
    size: u32,
    value: BigInt,
}

fn mergeable<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> Option<Mergeable> {
    let GenericProps::Store(record) = matchers::generic(cx.context, store) else {
        return None;
    };
    if record.volatile || record.ordering.is_some() {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, store);
    let (value, pointer) = (inputs[0], inputs[1]);
    let constant = matchers::int_constant(cx.context, value)?;
    let LlvmType::Integer(bits @ (8 | 16 | 32)) = cx.value_type(value) else {
        return None;
    };
    let (base, offset) = base_offset(cx, pointer);
    Some(Mergeable {
        base,
        offset,
        size: bits / 8,
        value: constant & ((BigInt::from(1) << bits) - 1),
    })
}

fn merge<X>(cx: &mut RewriteContext<'_, X>, second: OperationId, max_bytes: u32) -> bool {
    let state = crate::mir::state::input_state(cx.context, second);
    let crate::ir::ValueProducer::Operation(first) = cx.context.value(state).owner else {
        return false;
    };
    if cx.context.value(state).uses().len() != 1
        || cx.context.opcode(first) != GenericOp::Store.id()
        || cx.block_of(first) != cx.block_of(second)
    {
        return false;
    }
    let (Some(a), Some(b)) = (mergeable(cx, first), mergeable(cx, second)) else {
        return false;
    };
    let same_base = a.base == b.base
        || matches!(
            (matchers::global_symbol(cx.context, a.base), matchers::global_symbol(cx.context, b.base)),
            (Some(x), Some(y)) if x == y
        );
    if a.size != b.size || 2 * a.size > max_bytes || !same_base {
        return false;
    }
    let size = BigInt::from(a.size);
    let (low, high, pointer) = if b.offset == &a.offset + &size {
        (a.value, b.value, first)
    } else if a.offset == &b.offset + &size {
        (b.value, a.value, second)
    } else {
        return false;
    };
    let bits = 16 * a.size;
    let mut value = low | (high << (8 * a.size));
    if (&value >> (bits - 1)) != BigInt::from(0) {
        value -= BigInt::from(1) << bits;
    }
    let GenericProps::Store(record) = matchers::generic(cx.context, pointer) else {
        return false;
    };
    let align = record.align;
    let address = matchers::data_inputs(cx.context, pointer)[1];
    let first_state = crate::mir::state::input_state(cx.context, first);
    let merged = cx
        .build(GenericOp::Store)
        .before(second)
        .fresh()
        .ty(&LlvmType::Void)
        .operand(Arg::Const(Const::Int(LlvmType::Integer(bits), value)))
        .operand(address)
        .state(first_state)
        .fields(Fields::new().align(align))
        .emit()
        .expect("a store");
    let result = cx.context.operation(merged).results()[0];
    let old = cx.context.operation(second).results()[0];
    cx.context.replace_uses_with(old, Some(result));
    cx.context.invalidate_operation(second);
    cx.context.invalidate_operation(first);
    true
}

/// Contract eligible store pairs to a fixed point, preserving state order.
pub fn merge_constant_stores<X>(cx: &mut RewriteContext<'_, X>, max_bytes: u32) -> bool {
    if !cx.layout.little_endian() || max_bytes < 2 {
        return false;
    }
    let mut changed = false;
    let mut again = true;
    while again {
        again = false;
        for block in cx.blocks() {
            for operation in cx.context.block(block).operations().to_vec() {
                if cx.context.is_live(operation)
                    && cx.context.opcode(operation) == GenericOp::Store.id()
                    && merge(cx, operation, max_bytes)
                {
                    again = true;
                    changed = true;
                }
            }
        }
    }
    changed
}
