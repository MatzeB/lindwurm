//! Calls: the rules of intrinsic calls, by the specification they are in (Python's
//! `isel/simplify/calls.py`).
//!
//! [`simplify_call`] is the `I_BuiltinCall` rule. It reads the intrinsic a call calls and its
//! data arguments, and leaves calls of other functions alone. [`keeps_operation`] says whether
//! a simplified call must stay for its effects, as wouldInstructionBeTriviallyDead does.
use super::context::{
    Props, Simplified, Sx, Term, declared_function, intrinsic, intrinsic_base, producer,
    property_flags,
};
use super::fp_arithmetic::{FP_INTRINSICS, constrained_environment, simplify_fp_call};
use super::integer_builtins::simplify_integer_call;
use super::vectors::{VECTOR_INTRINSICS, simplify_vector_call};
use crate::ir::OperationId;
use crate::mir::generic::GenericProps;
use crate::mir::{DataValue, GenericOp, LlvmType};

/// The base name of the intrinsic a call's callee operand names.
pub fn called_intrinsic(sx: &Sx<'_>, term: &Term) -> Option<String> {
    let target = producer(sx, term, GenericOp::Global)?;
    let GenericProps::LlvmSource(source) = sx.generic(target) else {
        return None;
    };
    let (DataValue::Symbol(name) | DataValue::TypedSymbol(_, name)) = &source.payload else {
        return None;
    };
    // Python's `isinstance(source.value, Function)`: the symbol names a function.
    declared_function(sx, name)?;
    name.starts_with("llvm.").then(|| intrinsic_base(name))
}

pub fn simplify_call(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    // Python's builtin_name(): the properties of a builtin call.
    let Props::Op(call) = properties else {
        return None;
    };
    let GenericProps::BuiltinCall(record) = sx.generic(call) else {
        return None;
    };
    let name = intrinsic_base(&record.callee_name);
    let arguments: Vec<Term> = operands
        .iter()
        .filter(|operand| match operand {
            Term::Const(_) => true,
            Term::Value(value) => !sx.is_state(*value),
        })
        .cloned()
        .collect();
    if FP_INTRINSICS.contains(&name.as_str()) {
        let flags = property_flags(sx, properties);
        return simplify_fp_call(sx, &name, &arguments, ty, flags);
    }
    if VECTOR_INTRINSICS.contains(&name.as_str()) {
        return simplify_vector_call(sx, &name, &arguments, ty);
    }
    simplify_integer_call(sx, &name, &arguments, ty)
}

/// Whether a call is kept when its result is replaced: a constrained call with strict
/// exceptions.
pub fn keeps_operation(sx: &Sx<'_>, operation: OperationId) -> bool {
    if sx.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some(&result) = sx.mir.operation(operation).results().first() else {
        return false;
    };
    let Some((name, arguments)) = intrinsic(sx, &Term::Value(result)) else {
        return false;
    };
    if !name.starts_with("llvm.experimental.constrained.") {
        return false;
    }
    let terms: Vec<Term> = arguments.into_iter().map(Term::Value).collect();
    constrained_environment(sx, &terms).is_none_or(|env| env.exceptions == "strict")
}
