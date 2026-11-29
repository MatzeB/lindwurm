//! Recover whole-word memory idioms after free-width demotion (Python `x86/isel/word_rewrites.py`).
//!
//! These target rules run after the narrowing fixpoint, so their whole-word forms survive until
//! selection. They do not move memory accesses in state.
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::build_iconst;
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::GenericProps;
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
    let state = input_state(cx.context, load);
    let block = cx.block_of(load);
    let [result, new_state] = crate::isel::generic_build::build_values(
        cx.context,
        block,
        crate::mir::GenericOp::Load,
        [
            crate::isel::generic_build::ResultType::result_type(&wide),
            crate::mir::Type::State,
        ],
        &[pointer, state],
        crate::mir::generic::Load {
            align,
            ..crate::mir::generic::Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let mask = build_iconst(cx.context, cx.function, &wide, mask);
    let replacement = cx.build_value(
        cx.block_of(store),
        GenericOp::And,
        &wide,
        &[result, mask],
        crate::mir::generic::BinOp::new(),
    );
    let slot = cx.context.operation(store).operands()[0];
    cx.context.set_operand(slot, Some(replacement));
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
    RewriteRule::new("R_WIDEN_MASKED_RMW", widen_masked_rmw).on_operations(&[GenericOp::Store])
}

/// Whether no block of `loop_id`, nested loops included, calls.
fn call_free_loop(
    cx: &RewriteContext<'_, GenericExtra>,
    loops: &crate::graph::loops::LoopInfo<crate::ir::BlockId>,
    loop_id: crate::graph::loops::LoopId,
) -> bool {
    loops.loops[loop_id.0]
        .members
        .iter()
        .all(|member| match member {
            crate::graph::loops::Member::Loop(inner) => call_free_loop(cx, loops, *inner),
            crate::graph::loops::Member::Node(block) => {
                !cx.context.block(*block).operations().iter().any(|&o| {
                    matches!(
                        GenericOp::from_id(cx.context.opcode(o)),
                        Some(GenericOp::Call | GenericOp::Invoke)
                    )
                })
            }
        })
}

/// A destructive low-word mask competing with the shifted field (Python `_competing_word_mask`).
///
/// A plain shift plus free truncation does not justify a BEXTR control register. With another
/// word-sized AND, an untied extraction can instead avoid preserving the source for two
/// destructive operations. Byte/word masks already have untied MOVZX forms.
fn competing_word_mask(
    cx: &RewriteContext<'_, GenericExtra>,
    source: ValueId,
    block: Option<crate::ir::BlockId>,
) -> bool {
    use crate::ir::OperandOwner;
    for &use_ in matchers::data_uses(cx.context, source) {
        let OperandOwner::Operation(mut operation) = cx.context.operand(use_).owner else {
            continue;
        };
        let mut value = source;
        if cx.context.opcode(operation) == GenericOp::Trunc.id() {
            value = cx.result(operation);
            let readers = matchers::data_uses(cx.context, value);
            if cx.value_type(value) != LlvmType::Integer(32) || readers.len() != 1 {
                continue;
            }
            let OperandOwner::Operation(reader) = cx.context.operand(readers[0]).owner else {
                continue;
            };
            operation = reader;
        }
        if cx.context.opcode(operation) != GenericOp::And.id()
            || cx.context.operation(operation).block != block
        {
            continue;
        }
        let parts = matchers::data_inputs(cx.context, operation);
        let other = if parts[0] == value {
            parts[1]
        } else {
            parts[0]
        };
        if matchers::int_constant(cx.context, other).is_some_and(|mask| {
            *mask > BigInt::from(0xFFFF) && *mask < BigInt::from(0x8000_0000u32)
        }) {
            return true;
        }
    }
    false
}

/// Expose the low dword of a shifted qword to the BEXTR selector (Python `_truncated_field`,
/// combinespec combine.bitfield.extract): a contiguous field entirely inside 64 bits, with its
/// shift used once, in a call-free loop nest.
fn truncated_field(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    if cx.value_type(cx.result(operation)) != LlvmType::Integer(32) {
        return false;
    }
    let shifted = matchers::data_inputs(cx.context, operation)[0];
    let wide = cx.value_type(shifted);
    if wide != LlvmType::Integer(64)
        || !matchers::matches(cx.context, shifted, &[GenericOp::Lshr, GenericOp::Ashr])
        || matchers::data_uses(cx.context, shifted).len() != 1
    {
        return false;
    }
    let shift = matchers::defining_op(cx.context, shifted).expect("a shift");
    let parts = matchers::data_inputs(cx.context, shift);
    let (source, amount) = (parts[0], parts[1]);
    let block = cx.context.operation(operation).block;
    if !competing_word_mask(cx, source, block) {
        return false;
    }
    match matchers::int_constant(cx.context, amount) {
        Some(start) if *start > BigInt::from(0) && *start <= BigInt::from(32) => {}
        _ => return false,
    }
    crate::isel::generic_rewrite::ensure_loops(cx);
    let loops = cx.extra.loops.as_ref().expect("loops");
    let Some(&mut_loop) = loops.node_to_loop.get(&block.expect("a placed operation")) else {
        return false;
    };
    if loops.loops[mut_loop.0].depth == 0 {
        return false;
    }
    let mut outer = mut_loop;
    while let Some(parent) = loops.loops[outer.0].parent
        && loops.loops[parent.0].depth > 0
    {
        outer = parent;
    }
    if !call_free_loop(cx, loops, outer) {
        return false;
    }
    let mask = build_iconst(cx.context, cx.function, &wide, BigInt::from(u32::MAX));
    let field = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &wide,
        &[shifted, mask],
        crate::mir::generic::BinOp::new(),
    );
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        LlvmType::Integer(32),
        &[field],
        crate::mir::generic::Cast::new(),
    );
    crate::isel::generic_rewrite::replace(cx, operation, result);
    true
}

/// Python's `R_TRUNCATED_FIELD`; x86 lists it on BMI targets with fast BEXTR.
pub fn rule_truncated_field() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_TRUNCATED_FIELD", truncated_field).on_operations(&[GenericOp::Trunc])
}
