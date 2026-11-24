//! Recover whole-word memory idioms after free-width demotion (Python `x86/isel/word_rewrites.py`).
//!
//! These target rules run after the narrowing fixpoint, so their whole-word forms survive until
//! selection. They do not move memory accesses in state.
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_rewrite::{GenericExtra, constant, emit};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

fn unordered(cx: &RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    match matchers::generic(cx.context, operation) {
        GenericProps::Load(access) => !access.volatile && access.ordering.is_none(),
        GenericProps::Store(access) => !access.volatile && access.ordering.is_none(),
        _ => false,
    }
}

/// Restore a masked narrow load to the width its immediate store writes (Python
/// `_widen_masked_rmw`).
///
/// Reading the additional bytes is safe at this state position: the next ordered effect writes
/// the same bytes, and the mask discards their bits. Only an exact, private value chain and a
/// single load-to-store state edge qualify; volatile and atomic accesses keep their widths.
fn widen_masked_rmw(cx: &mut RewriteContext<'_, GenericExtra>, store: OperationId) -> bool {
    if !unordered(cx, store) || !cx.layout.little_endian() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, store);
    let (value, pointer) = (inputs[0], inputs[1]);
    let wide = cx.value_type(value);
    let LlvmType::Integer(wide_bits @ (32 | 64)) = wide else {
        return false;
    };
    let single = |cx: &RewriteContext<'_, GenericExtra>, value: ValueId| {
        cx.context.value(value).uses().len() == 1
    };
    let mut chain: Vec<OperationId> = Vec::new();
    let mut masked = value;
    if matchers::matches(cx.context, value, &[GenericOp::Zext]) {
        if !single(cx, value) {
            return false;
        }
        let extension = matchers::defining_op(cx.context, value).expect("a zext");
        chain.push(extension);
        masked = matchers::data_inputs(cx.context, extension)[0];
    }
    if !matchers::matches(cx.context, masked, &[GenericOp::And]) || !single(cx, masked) {
        return false;
    }
    let and = matchers::defining_op(cx.context, masked).expect("an and");
    chain.push(and);
    let parts = matchers::data_inputs(cx.context, and);
    let (mut a, mut b) = (parts[0], parts[1]);
    if matchers::int_constant(cx.context, a).is_some() {
        std::mem::swap(&mut a, &mut b);
    }
    let Some(mask) = matchers::int_constant(cx.context, b).cloned() else {
        return false;
    };
    if mask <= BigInt::from(0) {
        return false;
    }
    if matchers::matches(cx.context, a, &[GenericOp::Zext]) && single(cx, a) {
        let extension = matchers::defining_op(cx.context, a).expect("a zext");
        chain.push(extension);
        a = matchers::data_inputs(cx.context, extension)[0];
    }
    if !matchers::matches(cx.context, a, &[GenericOp::Load]) || !single(cx, a) {
        return false;
    }
    let load = matchers::defining_op(cx.context, a).expect("a load");
    let LlvmType::Integer(narrow_bits) = cx.value_type(a) else {
        return false;
    };
    let after = state_result(cx.context, load);
    if !(0 < narrow_bits && narrow_bits < wide_bits)
        || mask >= BigInt::from(1) << narrow_bits
        || cx.context.operation(load).block != cx.context.operation(store).block
        || !unordered(cx, load)
        || matchers::data_inputs(cx.context, load)[0] != pointer
        || input_state(cx.context, store) != after
        || cx.context.value(after).uses().len() != 1
    {
        return false;
    }
    let align = match matchers::generic(cx.context, load) {
        GenericProps::Load(record) => record.align,
        _ => 0,
    };
    let mut fields = Fields::new();
    if align != 0 {
        fields = fields.align(align as i64);
    }
    let state = input_state(cx.context, load);
    let widened = cx
        .build(GenericOp::Load)
        .before(load)
        .fresh()
        .ty(&wide)
        .operand(pointer)
        .state(state)
        .fields(fields)
        .emit()
        .expect("a well-formed load");
    cx.extra.made.insert(widened);
    let result = cx.result(widened);
    let mask = constant(cx, store, &wide, mask);
    let replacement = emit(cx, store, GenericOp::And, &[result, mask], &wide, 0, None);
    let slot = cx.context.operation(store).operands()[0];
    cx.context.set_operand(slot, Some(replacement));
    let new_state = state_result(cx.context, widened);
    cx.context.replace_uses_with(after, Some(new_state));
    for operation in chain {
        cx.context.invalidate_operation(operation);
    }
    cx.context.invalidate_operation(load);
    true
}

/// Python's `R_WIDEN_MASKED_RMW`. Target-dependent: x86 can select the recovered whole-word AND
/// as a memory read-modify-write.
pub fn rule_widen_masked_rmw() -> RewriteRule<GenericExtra> {
    RewriteRule::new(widen_masked_rmw).on_operations(&[GenericOp::Store])
}
