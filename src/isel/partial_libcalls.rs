//! Inline the common case of `sqrt` and `sqrtf` calls in generic MIR, as LLVM's
//! PartiallyInlineLibCalls does (Python's `isel/partial_libcalls.py`).
//!
//! A call to the C library's `sqrt` or `sqrtf` that may set `errno` becomes the square root
//! instruction (`llvm.sqrt`), and only where the argument is negative or NaN, where the
//! instruction's NaN result is right but `errno` has to be set as well, the call itself:
//!
//! ```text
//!     %r = llvm.sqrt(%x)
//!     br (fcmp oge %x, 0.0), ^split(%r), ^call.sqrt
//!   ^call.sqrt:
//!     %r2 = sqrt(%x)
//!     br ^split(%r2)
//! ```
//!
//! What reads the call's result moves into the join (`split_after`). The library call branch is
//! predicted as rarely taken as an unordered comparison, so that block layout puts it out of
//! line and the register allocator its spills and reloads there.
//!
//! A call that does not write memory, `errno` included, becomes the intrinsic alone, as
//! SelectionDAGBuilder selects one: `sqrt` and `sqrtf`, and the roundings `floor`, `ceil`,
//! `trunc`, `rint`, `nearbyint` and `roundeven` with their `f` forms, which never set `errno`.
//!
//! A call qualifies as LLVM's TargetLibraryInfo would recognize it (`calls::library_function`).
//! A square root that may set `errno` needs a fast square root of the type in the target too.
use super::calls::{call_writes_memory, library_function};
use super::rewrite::builder::{self, Const};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::bytes::ByteStrExt;
use crate::graph::branch_probability::{FPH_ORD_WEIGHT, FPH_UNO_WEIGHT, taken_probabilities};
use crate::ir::OperationId;
use crate::mir::generic::{Fields, Predicate};
use crate::mir::state::{arbitrary_state, state_result};
use crate::mir::{GenericOp, LlvmType, Type};
use std::rc::Rc;

/// The type of the library function and the intrinsic where it writes no memory, by name.
fn intrinsic_of(name: &str) -> Option<(LlvmType, String)> {
    let (function, suffix) = match name.strip_suffix('f') {
        Some(stem) if is_rounding(stem) => (stem, "f"),
        _ if is_rounding(name) => (name, ""),
        _ => return None,
    };
    let (ty, intrinsic_suffix) = if suffix.is_empty() {
        (LlvmType::Double, "f64")
    } else {
        (LlvmType::Float, "f32")
    };
    Some((ty, format!("llvm.{function}.{intrinsic_suffix}")))
}

fn is_rounding(name: &str) -> bool {
    matches!(
        name,
        "sqrt" | "floor" | "ceil" | "trunc" | "rint" | "nearbyint" | "roundeven"
    )
}

const CALLEES: [&str; 14] = [
    "sqrt",
    "floor",
    "ceil",
    "trunc",
    "rint",
    "nearbyint",
    "roundeven",
    "sqrtf",
    "floorf",
    "ceilf",
    "truncf",
    "rintf",
    "nearbyintf",
    "roundevenf",
];

fn function_type(ty: &LlvmType) -> LlvmType {
    LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: vec![ty.clone()],
        variadic: false,
    }
}

/// The call of the square root intrinsic, ordered after nothing.
fn instruction<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    ty: &LlvmType,
    intrinsic: &str,
) -> Result<OperationId, String> {
    let signature = function_type(ty);
    cx.declare_function(intrinsic, &signature);
    let argument = cx.call_arguments(call)[0];
    let target = crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Global(POINTER, intrinsic.to_string()),
    );
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = arbitrary_state(cx.context, entry);
    let properties = crate::isel::calls::build_call_properties(
        GenericOp::Call,
        Fields::new().function_type(&signature).num_arguments(1),
        None,
    )?;
    let block = cx.block_of(call);
    let operation = cx.build_call(block, ty, &[target, argument, state], properties)?;
    cx.context.add_result(operation, Type::State);
    Ok(operation)
}

const POINTER: LlvmType = LlvmType::Pointer { address_space: 0 };

fn inline<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    ty: &LlvmType,
    intrinsic: &str,
) -> Result<(), String> {
    let block = cx.block_of(call);
    let label = cx.context.block(block).label.clone();
    let (join, state) = cx.split_after(call, label.with_suffix(".split"));

    let fast_op = instruction(cx, call, ty, intrinsic)?;
    let fast = cx.context.operation(fast_op).results()[0];
    let argument = cx.call_arguments(call)[0];
    let zero = crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Float(ty.clone(), "0x0p+0".into()),
    );
    let block = cx.block_of(call);
    let condition = cx.build_value(
        block,
        GenericOp::Fcmp,
        LlvmType::Integer(1),
        &[argument, zero],
        crate::mir::generic::Compare::new(Predicate::Oge),
    );

    // The call moves to the library block; what read its results reads the join's arguments.
    let library = cx.new_block("call.sqrt");
    cx.move_to_block(call, library);
    let call_result = cx.result(call);
    let result = cx.context.add_argument(join, Type::Llvm(ty.mir_text()));
    cx.context.replace_uses_with(call_result, Some(result));
    let old_state = state_result(cx.context, call);
    let join_state = cx.context.block(join).arguments()[0];
    cx.context.replace_uses_with(old_state, Some(join_state));

    // The library call is predicted as rarely taken as an unordered comparison.
    let [taken, not_taken] = taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT);
    cx.branch(
        block,
        Some(condition),
        &[(join, &[state, fast]), (library, &[state])],
        Some(&[taken as u32, not_taken as u32]),
    )?;
    let library_state = state_result(cx.context, call);
    cx.branch(
        library,
        None,
        &[(join, &[library_state, call_result])],
        None,
    )?;
    cx.context.move_block_after(library, join);
    Ok(())
}

/// Use the intrinsic, retaining a cold library call where errno needs it.
fn rewrite_sqrt_libcall<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    fast_sqrt: &dyn Fn(&LlvmType) -> bool,
) -> bool {
    let Some(name) = cx.callee_name(call) else {
        return false;
    };
    let Some((ty, intrinsic)) = intrinsic_of(&name) else {
        return false;
    };
    let signature = function_type(&ty);
    if library_function(cx.context, cx.data.as_ref(), cx.function, call, &signature).is_none() {
        return false;
    }
    if !call_writes_memory(cx.context, cx.data.as_ref(), call) {
        let Some(view) = matchers::call_view(cx.context, call) else {
            return false;
        };
        let Type::Llvm(text) = view.function_type else {
            return false;
        };
        let actual = LlvmType::from_mir_text(text);
        cx.declare_function(&intrinsic, &actual);
        let target = crate::isel::generic_build::build_constant(
            cx.context,
            cx.function,
            &Const::Global(POINTER, intrinsic.clone()),
        );
        builder::set_operand(cx.context, call, 0, target);
        builder::specialize_call(cx.context, cx.data.as_ref(), call).expect("an intrinsic call");
        true
    } else if intrinsic.starts_with("llvm.sqrt.") && fast_sqrt(&ty) {
        inline(cx, call, &ty, &intrinsic).expect("the inline expansion");
        true
    } else {
        false
    }
}

/// The rule for the libm calls this module rewrites, with the target's fast square root.
pub fn partial_libcall_rule<X: 'static>(
    fast_sqrt: impl Fn(&LlvmType) -> bool + 'static,
) -> RewriteRule<X> {
    let fast_sqrt: Rc<dyn Fn(&LlvmType) -> bool> = Rc::new(fast_sqrt);
    RewriteRule::new("rewrite_sqrt_libcall", move |cx, call| {
        rewrite_sqrt_libcall(cx, call, fast_sqrt.as_ref())
    })
    .on_callees(&CALLEES)
}
