//! Build calls to runtime helpers in generic MIR.
use crate::ir::OperationId;
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::build_constant;
use crate::isel::rewrite::{RewriteContext, builder::Const};
use crate::mir::{GenericOp, LlvmType, generic::Fields};
/// Whether `operation` reads no state or the arbitrary one (Python's `_reads_no_order`).
pub(crate) fn reads_no_order<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> bool {
    crate::mir::state::optional_input_state(cx.context, operation)
        .is_none_or(|state| crate::mir::state::is_arbitrary(cx.context, state))
}

/// A call of a runtime library function made in front of `anchor`; the caller gives it its state.
/// `unordered` when it stands for an operation with nothing to order, and so reads the arbitrary
/// state.
pub(crate) fn emit_runtime_call<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    name: &str,
    ty: &LlvmType,
    arguments: &[crate::ir::ValueId],
    state: Option<crate::ir::ValueId>,
    unordered: bool,
) -> OperationId {
    let block = cx.block_of(anchor);
    build_runtime_call(cx, block, name, ty, arguments, state, unordered)
}

/// A call of the runtime function `name` at the end of `block` (Python's `build_runtime_call`),
/// with `state` as its last operand and a state result where there is one; `unordered` when it
/// stands for an operation with nothing to order, and so reads the arbitrary state.
pub fn build_runtime_call<X>(
    cx: &mut RewriteContext<'_, X>,
    block: crate::ir::BlockId,
    name: &str,
    ty: &LlvmType,
    arguments: &[crate::ir::ValueId],
    state: Option<crate::ir::ValueId>,
    unordered: bool,
) -> OperationId {
    let function_type = LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    cx.declare_function(name, &function_type);
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(LlvmType::Pointer { address_space: 0 }, name.to_string()),
    );
    let mut fields = Fields::new()
        .function_type(&function_type)
        .num_arguments(arguments.len())
        .runtime_call(true);
    if unordered {
        fields.set(
            "attributes",
            crate::isel::call_state::unordered_attributes(),
        );
    }
    let properties = build_call_properties(GenericOp::Call, fields, None).expect("a call");
    let mut operands = vec![callee];
    operands.extend_from_slice(arguments);
    operands.extend(state);
    let call = cx
        .build_call(block, ty, &operands, properties)
        .expect("a runtime call");
    if state.is_some() {
        cx.context.add_result(call, crate::mir::Type::State);
    }
    call
}
