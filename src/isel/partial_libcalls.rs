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
//! A call qualifies as LLVM's TargetLibraryInfo would recognize it ([`calls::library_function`]).
//! A square root that may set `errno` needs a fast square root of the type in the target too.
use super::calls::{call_writes_memory, library_function};
use super::rewrite::builder::{self, Arg, Const, Options};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::graph::branch_probability::{FPH_ORD_WEIGHT, FPH_UNO_WEIGHT, taken_probabilities};
use crate::ir::OperationId;
use crate::mir::generic::Fields;
use crate::mir::state::{arbitrary_state, state_result};
use crate::mir::{GenericOp, LlvmType, OperationProperties, Type};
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
    let argument = matchers::call_arguments(cx.context, call)[0];
    let block = cx.context.operation(call).block.expect("a placed call");
    let target = builder::as_value(
        cx.context,
        block,
        &Arg::Const(Const::Global(
            LlvmType::Pointer { address_space: 0 },
            intrinsic.to_string(),
        )),
    );
    builder::insert_before(
        cx.context,
        call,
        matchers::defining_op(cx.context, target).unwrap(),
    );
    let mut fields = Fields::default();
    fields.set("function_type", Type::Llvm(signature.mir_text()));
    fields.set("num_arguments", 1_i64);
    let operation = builder::emit(
        cx.context,
        cx.data.as_ref(),
        block,
        GenericOp::Call,
        Some(ty),
        &[Arg::Value(target), Arg::Value(argument)],
        Options::default(),
        fields,
    )?;
    builder::insert_before(cx.context, call, operation);
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = arbitrary_state(cx.context, entry);
    crate::mir::add_mi_operand(cx.context, operation, Some(state), None);
    cx.context.add_result(operation, Type::State);
    Ok(operation)
}

fn inline<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    ty: &LlvmType,
    intrinsic: &str,
) -> Result<(), String> {
    let block = cx.context.operation(call).block.expect("a placed call");
    let label = cx.context.block(block).label.clone();
    let (join, state) = cx.split_after(call, &format!("{label}.split"));
    let fast_op = instruction(cx, call, ty, intrinsic)?;
    let fast = cx.context.operation(fast_op).results()[0];
    let argument = matchers::call_arguments(cx.context, call)[0];
    let zero = builder::as_value(
        cx.context,
        block,
        &Arg::Const(Const::Float(ty.clone(), "0x0p+0".into())),
    );
    builder::insert_before(
        cx.context,
        call,
        matchers::defining_op(cx.context, zero).unwrap(),
    );
    let mut fields = Fields::default();
    fields.set("pred", crate::mir::generic::Predicate::Oge);
    let compare = builder::emit_before(
        cx.context,
        cx.data.as_ref(),
        call,
        GenericOp::Fcmp,
        Some(&LlvmType::Integer(1)),
        &[Arg::Value(argument), Arg::Value(zero)],
        fields,
    )?;
    let condition = cx.context.operation(compare).results()[0];

    let library = cx.new_block("call.sqrt");
    // The call moves to the library block, reading its state from its argument.
    cx.context
        .move_operations_where(block, library, |op| op == call);
    let library_state = cx.context.block(library).arguments()[0];
    let call_state_operand = crate::mir::state::state_operand(cx.context, call);
    cx.context
        .set_operand(call_state_operand, Some(library_state));

    let result_type = Type::Llvm(ty.mir_text());
    let result = cx.context.add_argument(join, result_type);
    let call_result = matchers::result_value(cx.context, call);
    cx.context.replace_uses_with(call_result, Some(result));
    let old_state = state_result(cx.context, call);
    let join_state = cx.context.block(join).arguments()[0];
    cx.context.replace_uses_with(old_state, Some(join_state));

    let branch = builder::emit(
        cx.context,
        cx.data.as_ref(),
        block,
        GenericOp::Br,
        None,
        &[Arg::Value(condition)],
        Options::default(),
        Fields::default(),
    )?;
    cx.context.add_successor(block, join, &[state, fast]);
    cx.context.add_successor(block, library, &[state]);
    let [taken, not_taken] = taken_probabilities(FPH_ORD_WEIGHT, FPH_UNO_WEIGHT);
    cx.context
        .properties_mut::<OperationProperties>(branch)
        .expect("MIR properties")
        .successor_probabilities = Some(vec![taken as u32, not_taken as u32]);
    builder::emit(
        cx.context,
        cx.data.as_ref(),
        library,
        GenericOp::Br,
        None,
        &[],
        Options::default(),
        Fields::default(),
    )?;
    cx.context.add_successor(
        library,
        join,
        &[state_result(cx.context, call), call_result],
    );
    cx.context.move_block_after(library, join);
    Ok(())
}

/// Use the intrinsic, retaining a cold library call where errno needs it.
fn rewrite_sqrt_libcall<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    fast_sqrt: &dyn Fn(&LlvmType) -> bool,
) -> bool {
    let Some(name) = matchers::callee_name(cx.context, call) else {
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
        let block = cx.context.operation(call).block.expect("a placed call");
        let target = builder::as_value(
            cx.context,
            block,
            &Arg::Const(Const::Global(
                LlvmType::Pointer { address_space: 0 },
                intrinsic.clone(),
            )),
        );
        builder::insert_before(
            cx.context,
            call,
            matchers::defining_op(cx.context, target).unwrap(),
        );
        builder::set_operand(cx.context, call, 0, &Arg::Value(target));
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
    RewriteRule::new(move |cx, call| rewrite_sqrt_libcall(cx, call, fast_sqrt.as_ref()))
        .on_callees(&CALLEES)
}
