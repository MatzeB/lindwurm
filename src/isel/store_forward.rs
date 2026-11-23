//! Forward ordinary loads from explicit same-block memory histories (Python's
//! `isel/store_forward.py`).
//!
//! Every required state path must reach an equal-address, equal-type ordinary store of the same
//! SSA value. Reads and provably disjoint ordinary stores may be crossed; calls, atomic/volatile
//! accesses, unknown aliases and block boundaries stop the proof. Pointer comparisons include
//! constant-displacement arguments whose every incoming edge seeds or preserves that
//! displacement. There is no CFG memory dataflow or speculative read/write motion.
use super::memory_disambiguate::{pointer_difference, store_size, unordered_load};
use super::rewrite::builder::{Arg, replace_pure};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::generic::GenericProps;
use crate::mir::state::input_state;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::Zero;
use std::collections::HashSet;

fn supported(ty: &LlvmType) -> bool {
    let element = match ty {
        LlvmType::Vector { scalable: true, .. } => return false,
        LlvmType::Vector { element, .. } => element,
        other => other,
    };
    matches!(
        element,
        LlvmType::Float | LlvmType::Double | LlvmType::Integer(8 | 16 | 32 | 64)
    )
}

/// Eliminate one ordinary load proven to read a preceding stored value.
pub fn forward_stored_load<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> bool {
    if !unordered_load(cx, operation) {
        return false;
    }
    let ty = cx.value_type(cx.result(operation));
    if !supported(&ty) {
        return false;
    }
    let pointer = matchers::data_inputs(cx.context, operation)[0];
    let size = store_size(cx, &ty).expect("the size of a loaded value");
    let block = cx.context.operation(operation).block;
    let mut pending = vec![input_state(cx.context, operation)];
    let mut seen = HashSet::new();
    let mut replacement: Option<ValueId> = None;
    while let Some(state) = pending.pop() {
        if !seen.insert(state) {
            continue;
        }
        let ValueProducer::Operation(effect) = cx.context.value(state).owner else {
            return false;
        };
        if seen.len() > 64 || cx.context.operation(effect).block != block {
            return false;
        }
        if cx.context.opcode(effect) == GenericOp::StateJoin.id() {
            for &operand in cx.context.operation(effect).operands() {
                pending.push(matchers::operand_value(cx.context, operand));
            }
            continue;
        }
        if unordered_load(cx, effect) {
            pending.push(input_state(cx.context, effect));
            continue;
        }
        if cx.context.opcode(effect) != GenericOp::Store.id() {
            return false;
        }
        let GenericProps::Store(record) = matchers::generic(cx.context, effect) else {
            return false;
        };
        if record.volatile || record.ordering.is_some() {
            return false;
        }
        let inputs = matchers::data_inputs(cx.context, effect);
        let (stored, destination) = (inputs[0], inputs[1]);
        let distance = pointer_difference(cx, pointer, destination);
        if distance.as_ref().is_some_and(Zero::is_zero) && cx.value_type(stored) == ty {
            if replacement.is_some_and(|replacement| replacement != stored) {
                return false;
            }
            replacement = Some(stored);
            continue;
        }
        let Some(written_size) = store_size(cx, &cx.value_type(stored)) else {
            return false;
        };
        let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
            panic!("a load reads through a pointer");
        };
        let bits = cx
            .layout
            .pointer_size_bits(address_space)
            .expect("a pointer width");
        let Some(distance) = distance else {
            return false;
        };
        if !(BigInt::from(size) <= distance && distance <= (BigInt::from(1) << bits) - written_size)
        {
            return false;
        }
        pending.push(input_state(cx.context, effect));
    }
    let Some(replacement) = replacement else {
        return false;
    };
    replace_pure(cx.context, operation, &Arg::Value(replacement));
    true
}
