//! Lower resume and llvm.eh.typeid.for on generic MIR with landing pads.
use crate::ir::OperationId;
use crate::isel::generic_build::{build, build_iconst};
use crate::isel::rewrite::{RewriteContext, RewriteRule, builder::replace_pure, matchers};
use crate::isel::runtime_calls::emit_runtime_call;
use crate::mir::{
    GenericOp, LlvmType,
    generic::{Indices, Plain},
};

/// `resume` calls the unwinder's `_Unwind_Resume` with the exception pointer.
fn lower_resume<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> bool {
    let value = matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let block = cx.block_of(operation);
    let exception = cx.build_value(
        block,
        GenericOp::ExtractValue,
        &pointer,
        &[value],
        Indices::new(vec![0]),
    );
    let input = crate::mir::state::input_state(cx.context, operation);
    let call = emit_runtime_call(
        cx,
        operation,
        "_Unwind_Resume",
        &LlvmType::Void,
        &[exception],
        Some(input),
        false,
    );
    let state = *cx.context.operation(call).results().last().unwrap();
    // A fresh terminator rather than the parsed one, whose operand constraints no longer fit.
    build(cx.context, block, GenericOp::Unreachable, &[state], Plain);
    cx.context.invalidate_operation(operation);
    true
}

pub(crate) fn rule_lower_resume<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_LOWER_RESUME", lower_resume).on_operations(&[GenericOp::Resume])
}

/// The type ID of each type info the landing pads of the function catch or filter: its position,
/// from 1, in their first appearance, the pads in the order of the blocks and each one's clauses
/// from the last, as LLVM's addLandingPadInfo() and MachineFunction::getTypeIDFor() number them
/// (Python's `exception_type_ids()` in mir/exceptions.py). `llvm.eh.typeid.for` is that number,
/// and the type table of the LSDA follows it. A catch-all clause catches null, which takes a
/// number too.
fn exception_type_ids<X>(cx: &RewriteContext<'_, X>) -> Vec<Option<crate::bytes::ByteString>> {
    exception_type_ids_of(cx.context, &cx.blocks())
}

/// [`exception_type_ids`] of the function with `blocks`.
/// The type infos of the function's landing pads by type ID, with its personality: none for a
/// function without landing pads or a personality that names no global.
pub fn function_exceptions(
    cx: &crate::mir::Context,
    function: &crate::mir::MIFunction,
) -> Option<Vec<Option<crate::bytes::ByteString>>> {
    let blocks = function.blocks(cx);
    let has_pad = blocks
        .iter()
        .any(|&b| cx.block(b).properties.landing_pad_actions.is_some());
    let personality = function.personality.as_deref()?;
    if !has_pad || !personality.trim_start().starts_with("ptr @") {
        return None;
    }
    Some(exception_type_ids_of(cx, blocks))
}

fn exception_type_ids_of(
    context: &crate::mir::Context,
    blocks: &[crate::ir::BlockId],
) -> Vec<Option<crate::bytes::ByteString>> {
    let mut ids: Vec<Option<crate::bytes::ByteString>> = Vec::new();
    for &block in blocks {
        let Some(actions) = &context.block(block).properties.landing_pad_actions else {
            continue;
        };
        let clauses = crate::asm_emit::lsda::clause_type_infos(actions).unwrap_or_default();
        for infos in clauses.into_iter().rev() {
            for info in infos {
                if !ids.contains(&info) {
                    ids.push(info);
                }
            }
        }
    }
    ids
}

/// `llvm.eh.typeid.for` is the constant type ID of its type info, the selector value a landing
/// pad compares the unwinder's against.
fn lower_type_id<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> bool {
    let argument = cx.call_arguments(operation)[0];
    let info = matchers::global_symbol(cx.context, argument).cloned();
    let ids = exception_type_ids(cx);
    // A type info no landing pad names gets the next number, as in LLVM.
    let number = ids
        .iter()
        .position(|i| *i == info)
        .map_or(ids.len() + 1, |p| p + 1);
    let id = build_iconst(cx.context, cx.function, LlvmType::Integer(32), number);
    replace_pure(cx.context, operation, id);
    true
}

pub(crate) fn rule_lower_type_id<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_LOWER_TYPE_ID", lower_type_id).on_callee_prefixes(&["llvm.eh.typeid.for"])
}
