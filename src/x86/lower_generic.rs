//! Expand generic MIR before ABI planning and scalar legalization (Python's
//! `x86/isel/lower_generic.py`).
//!
//! Target choices (FMA availability and runtime calls) live here. `lower_x86_mir` runs the
//! lowering rules and the generic rewrites in one registry and one fixpoint
//! (`rewrite_generic_mir` with x86's limits), the lowering rules first where both have rules for
//! a key.
//!
//! Ported so far: the generic GEP and pointer-addition rules.
use crate::isel::generic_rewrite::{
    GenericExtra, rule_bswap, rule_double_fmul, rule_fold_constant_cast, rule_fold_constant_select, rule_gep,
    rule_narrow_ptradd, rule_peel_ptradd_offset,
};
use crate::isel::rewrite::{RewriteContext, Rewrites, apply_rewrites, module_layout, rewrites_of};
use crate::isel::lower_memops::memory_intrinsic;
use crate::isel::rewrite::builder::{Arg, Const, replace_call};
use crate::isel::rewrite::{RewriteRule, matchers};
use crate::ir::OperationId;
use crate::mir::generic::Fields;
use crate::mir::{GenericOp, LlvmType, Module};

/// `llvm.memcpy`, `llvm.memmove` and `llvm.memset` as calls of the C library's functions.
fn lower_memory_call(cx: &mut RewriteContext<'_, GenericExtra>, operation: OperationId) -> bool {
    if !matchers::call_view(cx.context, operation).expect("a call").bundles.is_empty() {
        return false;
    }
    // Nonvolatile address-space-zero routines with lengths of at most 64 bits.
    let Some(routine) = memory_intrinsic(cx, operation, 64, false).expect("a memory intrinsic") else {
        panic!("Unsupported memory intrinsic {}", cx.callee_name(operation).unwrap_or_default());
    };
    let arguments = cx.call_arguments(operation);
    let LlvmType::Integer(length_bits) = cx.value_type(arguments[2]) else {
        panic!("an integer length");
    };
    let pointer = LlvmType::Pointer { address_space: 0 };
    let (size_type, int_type) = (LlvmType::Integer(64), LlvmType::Integer(32));
    let (destination, mut source, mut length) = (arguments[0], arguments[1], arguments[2]);
    if routine == "memset" {
        let zext = cx.build(GenericOp::Zext).before(operation).ty(&int_type).operand(source).emit().expect("a zext");
        source = cx.result(zext);
    }
    if length_bits < 64 {
        let zext = cx.build(GenericOp::Zext).before(operation).ty(&size_type).operand(length).emit().expect("a zext");
        length = cx.result(zext);
    }
    let function_type = LlvmType::Function {
        result: Box::new(pointer.clone()),
        parameters: vec![pointer.clone(), cx.value_type(source), size_type],
        variadic: false,
    };
    cx.declare_function(routine, &function_type);
    let call = cx
        .build(GenericOp::Call)
        .before(operation)
        .ty(&pointer)
        .operand(Arg::Const(Const::Global(pointer.clone(), routine.to_string())))
        .operands([destination, source, length])
        .fields(Fields::new().function_type(&function_type).num_arguments(3).runtime_call(true))
        .emit()
        .expect("a call");
    replace_call(cx.context, operation, call);
    true
}

fn rule_lower_memory_call() -> RewriteRule<GenericExtra> {
    RewriteRule::new(|cx, op| lower_memory_call(cx, op))
        .on_callee_prefixes(&["llvm.memcpy.", "llvm.memmove.", "llvm.memset."])
}

/// The registry of one function's lowering and generic rewrites.
pub fn x86_rewrites() -> Rewrites<GenericExtra> {
    rewrites_of(vec![
        rule_lower_memory_call(),
        rule_double_fmul(),
        rule_gep(),
        rule_peel_ptradd_offset(),
        rule_narrow_ptradd(),
        rule_fold_constant_cast(),
        rule_bswap(),
        rule_fold_constant_select(),
    ])
}

/// Expose all expansion-created operations before ABI/type legalization: the lowering and the
/// generic rewrites in one fixpoint, with x86's limits for the generic ones.
pub fn lower_x86_mir(module: &mut Module, function: usize) -> Result<bool, String> {
    let Module {
        context,
        functions,
        data,
        target,
        ..
    } = module;
    let layout = module_layout(target, data.as_ref());
    let extra = GenericExtra {
        free_narrow_bits: 32,
        cheap_factors: vec![3, 5, 9],
        free_load_extensions: true,
        ..GenericExtra::default()
    };
    let mut cx = RewriteContext::new(context, &functions[function], data, extra).with_layout(layout);
    apply_rewrites(&x86_rewrites(), &mut cx, true)
}
