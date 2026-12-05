//! 512-bit (ZMM) pieces for vector legalization with AVX-512 (Python's `_component_policy()`,
//! `_zmm_operation()`, `_target_intrinsic_bits()` and `narrow_target_intrinsics()` in
//! `x86/isel/vector_legalize.py`).
use super::features::Features;
use super::integer_multiply::{narrow_word_intrinsic, pmadd_lanes};
use super::vector_actions::{X86VectorLegalization, native_intrinsic};
use super::vector_policy::{
    X86VectorPolicy, element_bits, lane_only, legal_bits, zero_lane_insert, zmm_halves,
    zmm_registers,
};
use super::vector_ymm::{cost, vector_types, ymm_operation};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_components::is_constant_operation;
use crate::isel::vector_legalize::{VectorPolicy, lane_intrinsic, rejects};
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};

/// Lane-wise operations whose AVX-512 form works on ZMM registers lane by lane (and the
/// constants).
const ZMM_LANEWISE: [GenericOp; 13] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Fneg,
    GenericOp::Freeze,
    GenericOp::Load,
    GenericOp::Store,
];

/// The lane-wise intrinsics that have such a form: floating-point ones, and integer ones whose
/// 128-bit form is one instruction.
const ZMM_INTRINSICS: [&str; 13] = [
    "fmuladd", "fma", "sqrt", "fabs", "smax", "smin", "umax", "umin", "abs", "sadd", "uadd",
    "ssub", "usub",
];

/// Conversions between a vector of at most 256 bits and one of 512.
const ZMM_CONVERSIONS: [GenericOp; 9] = [
    GenericOp::Sitofp,
    GenericOp::Uitofp,
    GenericOp::Fptosi,
    GenericOp::Fptoui,
    GenericOp::Fpext,
    GenericOp::Fptrunc,
    GenericOp::Zext,
    GenericOp::Sext,
    GenericOp::Trunc,
];

fn vector(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector { count, element, .. } => Some((*count, element)),
        _ => None,
    }
}

/// Conversions with an AVX-512 form of ZMM registers: those between i32 and float or double
/// lanes, float and double lanes (`vcvt*`), integer extensions from a vector of at most 256 bits
/// (`vpmovsx`, `vpmovzx`), and truncations to one (`vpmov*`), each in one instruction.
fn zmm_conversion(cx: &RewriteContext<'_, ()>, operation: OperationId, name: GenericOp) -> bool {
    let source_value =
        matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
    let source = cx.value_type(source_value);
    let result = cx.value_type(cx.result(operation));
    let (Some((source_count, s)), Some((result_count, r))) = (vector(&source), vector(&result))
    else {
        return false;
    };
    if lane_only(&source)
        || lane_only(&result)
        || *s == LlvmType::Integer(1)
        || *r == LlvmType::Integer(1)
        || source_count != result_count
    {
        return false;
    }
    let integers = matches!(s, LlvmType::Integer(_)) && matches!(r, LlvmType::Integer(_));
    let floating = |t: &LlvmType| matches!(t, LlvmType::Float | LlvmType::Double);
    match name {
        GenericOp::Zext | GenericOp::Sext | GenericOp::Trunc => integers,
        GenericOp::Fpext => *s == LlvmType::Float && *r == LlvmType::Double,
        GenericOp::Fptrunc => *s == LlvmType::Double && *r == LlvmType::Float,
        GenericOp::Sitofp | GenericOp::Uitofp => *s == LlvmType::Integer(32) && floating(r),
        GenericOp::Fptosi | GenericOp::Fptoui => floating(s) && *r == LlvmType::Integer(32),
        _ => false,
    }
}

/// Whether `operation` puts a scalar into lane 0 of an undefined vector of 512 bits that only
/// splats of that lane read: the start of a splat, which selection takes the scalar of
/// (`vpbroadcast`).
fn zmm_broadcast_source(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    if cx.context.opcode(operation) != GenericOp::InsertElement.id() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    matchers::is_undef_or_poison(cx.context, inputs[0])
        && matchers::int_constant(cx.context, inputs[2]).is_some_and(|i| *i == 0.into())
        && matchers::data_uses(cx.context, cx.result(operation))
            .iter()
            .all(|&use_| match cx.context.operand(use_).owner {
                crate::ir::OperandOwner::Operation(owner) => zmm_broadcast(cx, owner),
                _ => false,
            })
}

/// Whether `operation` repeats lane 0 of such an insert in all lanes of a 512-bit vector.
fn zmm_broadcast(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    if cx.context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return false;
    }
    let source = matchers::data_inputs(cx.context, operation)[0];
    let Some(mask) = matchers::vector_mask(cx.context, cx.result(operation)) else {
        return false;
    };
    let Some(insert) = matchers::defining_op(cx.context, source) else {
        return false;
    };
    let inputs = matchers::data_inputs(cx.context, insert);
    mask.iter().all(|lane| lane.is_none_or(|l| l == 0))
        && cx.context.opcode(insert) == GenericOp::InsertElement.id()
        && matchers::is_undef_or_poison(cx.context, inputs[0])
        && matchers::int_constant(cx.context, inputs[2]).is_some_and(|i| *i == 0.into())
}

/// Whether `operation` has a selection for ZMM pieces: what `ZMM_LANEWISE` lists, products of
/// word, dword and qword lanes (`vpmullw`, `vpmulld`, `vpmullq`), shifts of such lanes, bitcasts
/// between vectors, the lane-wise intrinsics of `ZMM_INTRINSICS`, integer add/and/or/xor
/// reductions, conversions (`zmm_conversion()`), splats of a scalar, a scalar put into lane 0 of
/// zeros, and the shuffles that join or take apart 256-bit halves. The AVX-512 form of a
/// lane-wise one works on the whole register, lane by lane, so the 128-bit selection of the
/// operation means the same with it (`zmm_form()` in `x86/select/vectors.rs`).
fn zmm_operation(cx: &RewriteContext<'_, ()>, operation: OperationId, features: &Features) -> bool {
    let opcode = cx.context.opcode(operation);
    if is_constant_operation(opcode) {
        return true;
    }
    let Some(name) = GenericOp::from_id(opcode) else {
        return false;
    };
    if ZMM_LANEWISE.contains(&name) {
        return !match matchers::generic(cx.context, operation) {
            GenericProps::Load(access) => access.ordering.is_some(),
            GenericProps::Store(access) => access.ordering.is_some(),
            _ => false,
        };
    }
    if matches!(
        name,
        GenericOp::Mul | GenericOp::Shl | GenericOp::Lshr | GenericOp::Ashr
    ) {
        // The others the policy unrolls (`unroll()`).
        let ty = cx.value_type(cx.result(operation));
        return vector(&ty).is_some() && [16, 32, 64].contains(&element_bits(&ty));
    }
    if ZMM_CONVERSIONS.contains(&name) {
        return zmm_conversion(cx, operation, name);
    }
    if name == GenericOp::InsertElement {
        return zmm_broadcast_source(cx, operation) || zero_lane_insert(cx.context, operation);
    }
    if name == GenericOp::ShuffleVector {
        return zmm_broadcast(cx, operation) || zmm_halves(cx.context, operation).is_some();
    }
    if matches!(
        name,
        GenericOp::Bitcast | GenericOp::Ptrtoint | GenericOp::Inttoptr
    ) {
        // Between vectors of qword lanes or of any lanes: the same register.
        let result = cx.value_type(cx.result(operation));
        let source = cx.value_type(matchers::operand_value(
            cx.context,
            cx.context.operation(operation).operands()[0],
        ));
        return vector(&result).is_some()
            && vector(&source).is_some()
            && (name == GenericOp::Bitcast || element_bits(&result) == element_bits(&source));
    }
    if name == GenericOp::BuiltinCall {
        let target = cx.callee_name(operation).unwrap_or_default();
        if let Some(lanes) = pmadd_lanes(&target) {
            return lanes == 16;
        }
        if target.starts_with("llvm.vector.reduce.") {
            // The upper half onto the lower one, then as for 256 bits.
            let kind = target.split('.').nth(3).unwrap_or("");
            return ["add", "and", "or", "xor"].contains(&kind)
                && cx.call_arguments(operation).iter().all(|&v| {
                    matches!(vector(&cx.value_type(v)), Some((_, LlvmType::Integer(_))))
                });
        }
        let stem = target
            .strip_prefix("llvm.")
            .unwrap_or(&target)
            .split('.')
            .next()
            .unwrap_or("");
        return lane_intrinsic(&target).is_some()
            && ZMM_INTRINSICS.contains(&stem)
            && native_intrinsic(cx, operation, &target, features);
    }
    false
}

/// The bits of the widest vector of data `operation` defines or reads, masks and vectors of
/// lanes no register holds left out.
pub fn widest_bits(cx: &RewriteContext<'_, ()>, operation: OperationId) -> u64 {
    vector_types(cx, operation)
        .iter()
        .map(|t| u64::from(element_bits(t)) * vector(t).unwrap().0)
        .max()
        .unwrap_or(0)
}

/// The bits of the widest vector a target intrinsic of `component` reads or makes, 0 without
/// one: the pieces of the graph must hold it whole (`check_target_intrinsics()` in
/// `x86/vector_legalize.rs`).
pub fn target_intrinsic_bits(cx: &RewriteContext<'_, ()>, component: &[OperationId]) -> u64 {
    component
        .iter()
        .filter(|&&operation| {
            cx.context.opcode(operation) == GenericOp::BuiltinCall.id()
                && cx
                    .callee_name(operation)
                    .is_some_and(|name| name.starts_with("llvm.x86."))
        })
        .map(|&operation| widest_bits(cx, operation))
        .max()
        .unwrap_or(0)
}

impl X86VectorLegalization {
    /// The pieces of a graph: those of `ymm_policy()`, or ZMM pieces where the target has them
    /// (`zmm_registers()`), every operation on vectors of 512 bits or more has a ZMM form
    /// (`zmm_operation()`) and those of 256 bits could take YMM pieces, and that costs less
    /// (`cost()`).
    pub fn component_policy(
        &self,
        cx: &RewriteContext<'_, ()>,
        component: &[OperationId],
        arguments: &[ValueId],
    ) -> X86VectorLegalization {
        let chosen = self.ymm_policy(cx, component, arguments);
        if self.policy.ymm || !zmm_registers(&self.features) {
            return chosen;
        }
        // A target intrinsic of 512 bits needs them, whatever they cost.
        let forced = target_intrinsic_bits(cx, component) >= 512;
        let zmm = X86VectorLegalization {
            features: self.features.clone(),
            policy: X86VectorPolicy::ZMM,
        };
        let ymm = X86VectorLegalization {
            features: self.features.clone(),
            policy: X86VectorPolicy::YMM,
        };
        let mut wide = false;
        for &operation in component {
            for ty in vector_types(cx, operation) {
                let bits = u64::from(element_bits(&ty)) * vector(&ty).unwrap().0;
                if !bits.is_multiple_of(512) && !legal_bits(bits as u32, true, false) {
                    return chosen;
                }
            }
            let widest = widest_bits(cx, operation);
            if widest >= 512 {
                wide = true;
                if !zmm_operation(cx, operation, &self.features) && !rejects(&zmm, cx, operation) {
                    return chosen;
                }
            } else if widest == 256
                && !ymm_operation(cx, operation, &self.features)
                && ymm.narrow_lanes(cx, operation).is_none()
                && !rejects(&ymm, cx, operation)
            {
                return chosen;
            }
        }
        if !wide
            || component
                .iter()
                .any(|&op| rejects(&zmm, cx, op) && !rejects(&chosen, cx, op))
        {
            return chosen;
        }
        if !forced && cost(&zmm, cx, component) >= cost(&chosen, cx, component) {
            return chosen;
        }
        zmm
    }
}

/// Split each PMADDWD intrinsic wider than the pieces vector legalization gives its graph into
/// intrinsics of their width (`narrow_word_intrinsic()`): `word_product_rule()` makes the widest
/// form the target has, and a graph with an operation that has no form of that width takes
/// narrower pieces. A target intrinsic is otherwise legal or an error.
pub fn narrow_target_intrinsics(
    cx: &mut RewriteContext<'_, ()>,
    policy: &X86VectorLegalization,
) -> bool {
    let mut changed = false;
    for (component, arguments) in crate::isel::vector_components::vector_components(cx) {
        let chosen = policy.component_policy(cx, &component, &arguments);
        let widest = [4, 8, 16]
            .into_iter()
            .filter(|&lanes| {
                chosen.type_action(&LlvmType::Vector {
                    count: lanes,
                    scalable: false,
                    element: Box::new(LlvmType::Integer(32)),
                }) == super::vector_policy::TypeAction::Legal
            })
            .max()
            .expect("a legal dword vector");
        for operation in component {
            if cx.context.opcode(operation) == GenericOp::BuiltinCall.id()
                && cx
                    .callee_name(operation)
                    .is_some_and(|name| pmadd_lanes(&name).is_some())
            {
                changed |= narrow_word_intrinsic(cx, operation, widest);
            }
        }
    }
    changed
}
