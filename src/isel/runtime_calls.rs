//! Build calls to runtime helpers in generic MIR.
//! Lowerings return the new call so targets can split its boundary values.
use crate::ir::OperationId;
use crate::isel::calls::build_call_properties;
use crate::isel::generic_build::build_constant;
use crate::isel::rewrite::{RewriteContext, builder::Const};
use crate::isel::rewrite::{
    builder::{replace_call, replace_pure},
    matchers,
};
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

pub(crate) const I128_DIVISION: [(GenericOp, &str); 4] = [
    (GenericOp::Sdiv, "__divti3"),
    (GenericOp::Udiv, "__udivti3"),
    (GenericOp::Srem, "__modti3"),
    (GenericOp::Urem, "__umodti3"),
];

/// Divisions keep the original state, including the ordering of potential traps.
pub(crate) fn lower_i128_division<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<OperationId> {
    let ty = cx.value_type(cx.result(operation));
    if ty != LlvmType::Integer(128) {
        return None;
    }
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("an operation");
    let (_, helper) = I128_DIVISION
        .iter()
        .find(|(op, _)| *op == name)
        .expect("a division");
    let arguments = matchers::data_inputs(cx.context, operation);
    let call = emit_runtime_call(
        cx,
        operation,
        helper,
        &ty,
        &arguments,
        None,
        reads_no_order(cx, operation),
    );
    replace_call(cx.context, operation, call);
    Some(call)
}

pub(crate) const LIBM_FUNCTIONS: [&str; 24] = [
    "acos",
    "asin",
    "atan",
    "atan2",
    "cosh",
    "exp10",
    "roundeven",
    "sinh",
    "tanh",
    "ceil",
    "cos",
    "exp",
    "exp2",
    "floor",
    "log",
    "log10",
    "log2",
    "nearbyint",
    "pow",
    "rint",
    "round",
    "sin",
    "tan",
    "trunc",
];

/// Recognize and validate a scalar libm intrinsic before target selection.
pub(crate) fn libm_intrinsic<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<(&'static str, LlvmType)> {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return None;
    }
    let name = cx.callee_name(operation)?;
    let mut parts = name.split('.');
    parts.next()?;
    let function = match parts.next()? {
        "fma" => "fma",
        other => *LIBM_FUNCTIONS.iter().find(|&&f| f == other)?,
    };
    let ty = match parts.next()? {
        "f32" => LlvmType::Float,
        "f64" => LlvmType::Double,
        "f80" => LlvmType::X86Fp80,
        _ => return None,
    };
    if parts.next().is_some() {
        return None;
    }
    let arguments = cx.call_arguments(operation);
    let expected = match function {
        "fma" => 3,
        "atan2" | "pow" => 2,
        _ => 1,
    };
    if cx.value_type(cx.result(operation)) != ty
        || arguments.len() != expected
        || arguments.iter().any(|&a| cx.value_type(a) != ty)
    {
        panic!("Invalid floating-point intrinsic {name}");
    }
    Some((function, ty))
}

pub(crate) fn lower_libm_call<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    function: &str,
    ty: &LlvmType,
) -> OperationId {
    let arguments = cx.call_arguments(operation);
    let suffix = match ty {
        LlvmType::Float => "f",
        LlvmType::X86Fp80 => "l",
        _ => "",
    };
    let function = format!("{function}{suffix}");
    // It says it orders against nothing only where it read no state or the arbitrary one.
    let unordered = reads_no_order(cx, operation);
    let call = emit_runtime_call(cx, operation, &function, ty, &arguments, None, unordered);
    replace_call(cx.context, operation, call);
    call
}

pub(crate) const RUNTIME_FUNCTIONS: [(&str, &str, LlvmType, LlvmType); 8] = {
    use LlvmType::*;
    [
        ("llvm.ldexp.f32.i32", "ldexpf", Float, Integer(32)),
        ("llvm.ldexp.f64.i32", "ldexp", Double, Integer(32)),
        ("llvm.ldexp.f80.i32", "ldexpl", X86Fp80, Integer(32)),
        ("llvm.powi.f32.i32", "__powisf2", Float, Integer(32)),
        ("llvm.powi.f64.i32", "__powidf2", Double, Integer(32)),
        ("llvm.powi.f80.i32", "__powixf2", X86Fp80, Integer(32)),
        ("llvm.maxnum.f80", "fmaxl", X86Fp80, X86Fp80),
        ("llvm.minnum.f80", "fminl", X86Fp80, X86Fp80),
    ]
};

pub(crate) fn lower_runtime_function<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<OperationId> {
    if !matchers::call_view(cx.context, operation)
        .expect("a call")
        .bundles
        .is_empty()
    {
        return None;
    }
    let name = cx.callee_name(operation).expect("a runtime intrinsic");
    let (_, function, first, second) = RUNTIME_FUNCTIONS
        .into_iter()
        .find(|(n, ..)| *n == name)
        .unwrap();
    let args = cx.call_arguments(operation);
    assert!(
        args.len() == 2 && cx.value_type(args[0]) == first && cx.value_type(args[1]) == second,
        "Invalid floating-point intrinsic {name}"
    );
    let call = emit_runtime_call(
        cx,
        operation,
        function,
        &first,
        &args,
        None,
        reads_no_order(cx, operation),
    );
    replace_call(cx.context, operation, call);
    Some(call)
}

/// Pure operations have no state to transfer. The call reads the arbitrary state.
fn pure_runtime_call<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    name: &str,
    ty: &LlvmType,
) -> OperationId {
    let operands = matchers::data_inputs(cx.context, operation);
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let call = emit_runtime_call(cx, operation, name, ty, &operands, Some(state), true);
    let replacement_value = matchers::result_value(cx.context, call);
    replace_pure(cx.context, operation, replacement_value);
    call
}

/// A scalar `frem` calls libm's `fmod` (`fmodf` for float), which computes the same remainder,
/// truncated toward zero with the sign of the dividend. Like LLVM's libcall from the entry chain,
/// the call takes the arbitrary state: `frem` is pure, and `fmod` at most sets `errno`, which LLVM
/// does not order either.
pub(crate) fn lower_frem<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<OperationId> {
    let ty = cx.value_type(cx.result(operation));
    if !matches!(ty, LlvmType::Float | LlvmType::Double | LlvmType::X86Fp80) {
        return None;
    }
    let name = match ty {
        LlvmType::Double => "fmod",
        LlvmType::X86Fp80 => "fmodl",
        _ => "fmodf",
    };
    Some(pure_runtime_call(cx, operation, name, &ty))
}

pub(crate) const I128_CONVERSIONS: [GenericOp; 4] = [
    GenericOp::Sitofp,
    GenericOp::Uitofp,
    GenericOp::Fptosi,
    GenericOp::Fptoui,
];

pub(crate) fn lower_i128_conversion<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<OperationId> {
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("an operation");
    let ty = cx.value_type(cx.result(operation));
    let source = cx.value_type(cx.input(cx.result(operation), 0));
    let (int_type, float_type) = if matches!(name, GenericOp::Sitofp | GenericOp::Uitofp) {
        (&source, &ty)
    } else {
        (&ty, &source)
    };
    if *int_type != LlvmType::Integer(128) {
        return None;
    }
    let suffix = match float_type {
        LlvmType::Half => "hf",
        LlvmType::Float => "sf",
        LlvmType::Double => "df",
        LlvmType::X86Fp80 => "xf",
        _ => return None,
    };
    let helper = match name {
        GenericOp::Sitofp => format!("__floatti{suffix}"),
        GenericOp::Uitofp => format!("__floatunti{suffix}"),
        GenericOp::Fptosi => format!("__fix{suffix}ti"),
        GenericOp::Fptoui => format!("__fixuns{suffix}ti"),
        _ => unreachable!(),
    };
    Some(pure_runtime_call(cx, operation, &helper, &ty))
}
