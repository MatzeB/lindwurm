//! 512-bit (ZMM) pieces for vector legalization with AVX-512 (Python's `_component_policy()`,
//! `_zmm_operation()`, `_target_intrinsic_bits()` and `narrow_target_intrinsics()` in
//! `x86/isel/vector_legalize.py`).
use super::features::{FeatureAVX, FeatureAVX2, FeatureBWI, FeatureDQI, Features};
use super::integer_multiply::{narrow_word_intrinsic, pmadd_lanes};
use super::select::gather::{gather_wide_index, gather_zmm_legal};
use super::vector_actions::{
    DIVISIONS, X86VectorLegalization, mask_compare, native_intrinsic, splat_divisor,
};
use super::vector_masks::{X86MaskTarget, compare_width, mask_bits};
use super::vector_policy::{
    X86VectorPolicy, element_bits, lane_only, legal_bits, zmm_subvector, zmm_truncation,
    zmm_zero_upper,
};
use super::vector_ymm::{
    abi_boundary, avx_operation, cost, shuffle_plans, touches_wide_abi_vector, vector_types,
    ymm_operation,
};
use super::wide_intrinsics::{
    is_wide_intrinsic, narrowest_simd_form, split_wide_intrinsic, splits_to_generic,
};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{Const, build_constant, build_iconst, build_poison};
use crate::isel::masked_memory::{MaskedKind, masked_kind, masked_parts};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_components::{is_constant_operation, shared_vector, vector_components};
use crate::isel::vector_intrinsics::builtin_with;
use crate::isel::vector_legalize::{VectorPolicy, lane_intrinsic, rejects};
use crate::mir::generic::{GenericProps, Plain};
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
const ZMM_INTRINSICS: [&str; 14] = [
    "arithmetic",
    "fmuladd",
    "fma",
    "sqrt",
    "fabs",
    "smax",
    "smin",
    "umax",
    "umin",
    "abs",
    "sadd",
    "uadd",
    "ssub",
    "usub",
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
fn zmm_conversion(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    name: GenericOp,
    features: &Features,
) -> bool {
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
        GenericOp::Zext | GenericOp::Sext | GenericOp::Trunc => {
            integers
                && (element_bits(&source).max(element_bits(&result)) >= 32
                    || features.contains(FeatureBWI))
        }
        GenericOp::Fpext => *s == LlvmType::Float && *r == LlvmType::Double,
        GenericOp::Fptrunc => *s == LlvmType::Double && *r == LlvmType::Float,
        GenericOp::Sitofp | GenericOp::Uitofp => *s == LlvmType::Integer(32) && floating(r),
        GenericOp::Fptosi | GenericOp::Fptoui => floating(s) && *r == LlvmType::Integer(32),
        _ => false,
    }
}

/// Whether `operation` repeats lane 0 of an insert into an undefined vector in all lanes of a
/// 512-bit vector.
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
/// between vectors, the lane-wise intrinsics of `ZMM_INTRINSICS` and the 512-bit ones of
/// `simd_intrinsic()`, integer add/and/or/xor
/// reductions, conversions (`zmm_conversion()`), splats of a scalar, a scalar put into lane 0 of
/// zeros, and the shuffles that join or take apart 256-bit halves. The AVX-512 form of a
/// lane-wise one works on the whole register, lane by lane, so the 128-bit selection of the
/// operation means the same with it (`zmm_form()` in `x86/select/vectors.rs`).
/// Whether selection can move a ZMM vector's mask to and from lanes.
///
/// Mask copies and spills use KMOVQ, which needs BW. VPMOVD/Q2M and VPMOVM2D/Q also need DQ.
pub fn zmm_mask_lanes(width: u32, features: &Features) -> bool {
    features.contains(FeatureBWI) && (width < 32 || features.contains(FeatureDQI))
}

fn zmm_mask_compare(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    compare_width(cx, features, operation).is_some_and(|width| zmm_mask_lanes(width, features))
        && mask_compare(cx, operation, features)
}

/// Whether a qword division has a packed ZMM sequence (Python `_zmm_qword_divrem`).
pub(super) fn zmm_qword_divrem(name: GenericOp, features: &Features) -> bool {
    name == GenericOp::Udiv || (name == GenericOp::Urem && features.contains(FeatureDQI))
}

pub(super) fn zmm_operation(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let opcode = cx.context.opcode(operation);
    if is_constant_operation(opcode) {
        return true;
    }
    let Some(name) = GenericOp::from_id(opcode) else {
        return false;
    };
    let width = cx
        .context
        .operation(operation)
        .results()
        .first()
        .filter(|&&r| cx.context.value(r).ty != crate::mir::Type::State)
        .map(|&r| cx.value_type(r))
        .filter(|ty| {
            matches!(vector(ty), Some((_, element)) if *element != LlvmType::Integer(1))
                && !lane_only(ty)
        })
        .map(|ty| element_bits(&ty));
    let has_bw = features.contains(FeatureBWI);
    if name == GenericOp::Gather {
        // A YMM register of data does not ask for ZMM ones by itself: only a graph that needs
        // them anyway takes it (`component_policy()`).
        return gather_zmm_legal(cx.context, operation, features)
            && !gather_wide_index(cx.context, operation);
    }
    if name == GenericOp::Scatter {
        return true;
    }
    if ZMM_LANEWISE.contains(&name) {
        let narrow_arithmetic = matches!(name, GenericOp::Add | GenericOp::Sub)
            && matches!(width, Some(8 | 16))
            && !has_bw;
        let atomic = match matchers::generic(cx.context, operation) {
            GenericProps::Load(access) => access.ordering.is_some(),
            GenericProps::Store(access) => access.ordering.is_some(),
            _ => false,
        };
        return !narrow_arithmetic && !atomic;
    }
    if matches!(
        name,
        GenericOp::Mul | GenericOp::Shl | GenericOp::Lshr | GenericOp::Ashr
    ) {
        // The others the policy unrolls (`unroll()`).
        return width == Some(32)
            || (width == Some(16) && has_bw)
            || (width == Some(64) && (name != GenericOp::Mul || features.contains(FeatureDQI)));
    }
    if DIVISIONS.contains(&name) {
        // Multiply-high sequences of word and dword lanes by one divisor in all of them
        // (`select_constant_divrem()`); the others unroll.
        return (width == Some(32)
            || (width == Some(16) && has_bw)
            || (width == Some(64) && zmm_qword_divrem(name, features)))
            && splat_divisor(cx, operation).is_some();
    }
    if matches!(name, GenericOp::Icmp | GenericOp::Fcmp) {
        // Into a mask register, the mask's lanes from there (`vpmovm2*`).
        return zmm_mask_compare(cx, operation, features);
    }
    let first = cx
        .context
        .operation(operation)
        .operands()
        .first()
        .and_then(|&o| cx.context.operand(o).value);
    if name == GenericOp::Sext
        && first
            .and_then(|v| matchers::defining_op(cx.context, v))
            .is_some_and(|source| {
                matches!(
                    GenericOp::from_id(cx.context.opcode(source)),
                    Some(GenericOp::Icmp | GenericOp::Fcmp)
                ) && zmm_mask_compare(cx, source, features)
            })
    {
        return true;
    }
    if ZMM_CONVERSIONS.contains(&name) {
        return zmm_conversion(cx, operation, name, features);
    }
    if matches!(name, GenericOp::ExtractElement | GenericOp::InsertElement) {
        // At a constant index from or into the 128 bits that hold the lane, at a variable one
        // through a stack slot (`OperationAction::Stack`).
        return true;
    }
    if name == GenericOp::ShuffleVector {
        return (zmm_broadcast(cx, operation) && (!matches!(width, Some(8 | 16)) || has_bw))
            || zmm_subvector(cx.context, operation).is_some()
            || zmm_zero_upper(cx.context, operation).is_some()
            || shuffle_plans(cx, operation, features, 512).is_some()
            || zmm_truncation(cx.context, operation, features).is_some()
            || super::vector_policy::zmm_unit_broadcast(cx.context, operation, features).is_some()
            || super::vector_policy::zmm_lane_splat(cx.context, operation, features).is_some();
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
        if matches!(
            masked_kind(cx, operation),
            Some(MaskedKind::Load | MaskedKind::Store)
        ) {
            // Under a mask register as write mask; the policy keeps those of 32- and 64-bit lanes
            // (`masked_memory_legality()`), those of bytes come from
            // `x86/masked_byte_gather.rs`.
            let parts = masked_parts(cx, operation).expect("a masked access");
            return zmm_mask_lanes(element_bits(&parts.ty), features);
        }
        let target = cx.callee_name(operation).unwrap_or_default();
        if let Some(parts) = super::compress_expand::compress_expand(cx.context, operation) {
            return super::compress_expand::vector_bits(&parts.ty) == 512
                && super::compress_expand::compress_expand_legal(&parts, features);
        }
        if let Some(intrinsic) = super::simd_intrinsics::simd_intrinsic(&target) {
            return intrinsic.bits == 512 && intrinsic.supported(features);
        }
        if let Some(lanes) = pmadd_lanes(&target) {
            return lanes == 16 && has_bw;
        }
        if let Some((lane, _)) = mask_bits(&target) {
            return zmm_mask_lanes(lane, features);
        }
        if let Some((lane, lanes)) = super::vector_masks::mask_lanes(&target) {
            return lane * lanes == 512 && zmm_mask_lanes(lane, features);
        }
        if let Some((wide, .., bits)) = super::vector_policy::truncating_store(&target) {
            return bits == 512 && (wide != 16 || has_bw);
        }
        if let Some(bits) = super::vector_policy::carryless_multiply_bits(&target)
            .or_else(|| super::vector_policy::ternary_logic_bits(&target))
        {
            return bits == 512;
        }
        if let Some((_, bits, ..)) = crate::x86::gen_tables::folds::aes_instruction(&target) {
            return bits == 512;
        }
        if target.starts_with("llvm.vector.reduce.") {
            // The upper half onto the lower one, then as for 256 bits.
            let arguments = cx.call_arguments(operation);
            assert_eq!(arguments.len(), 1, "a reduction of one vector");
            let ty = cx.value_type(arguments[0]);
            let kind = target.split('.').nth(3).unwrap_or("");
            return match vector(&ty) {
                Some((_, &LlvmType::Integer(bits))) => {
                    ["add", "and", "or", "xor"].contains(&kind)
                        && (kind != "add" || has_bw || bits >= 32)
                }
                _ => false,
            };
        }
        let stem = target
            .strip_prefix("llvm.")
            .unwrap_or(&target)
            .split('.')
            .next()
            .unwrap_or("");
        return lane_intrinsic(&target).is_some()
            && ZMM_INTRINSICS.contains(&stem)
            && (!matches!(width, Some(8 | 16)) || has_bw)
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
    ///
    /// A graph that only ZMM pieces can hold takes them whatever they cost (`needed_bits()`). An
    /// operation without a ZMM form then works on halves or quarters of its vectors
    /// (`narrow_lanes()`), or is in a graph of its own by now (`cut_misfits()`).
    pub fn component_policy(
        &self,
        cx: &RewriteContext<'_, ()>,
        component: &[OperationId],
        arguments: &[ValueId],
    ) -> X86VectorLegalization {
        let needed = needed_bits(self, cx, component, arguments);
        let mut zmm = X86VectorLegalization::new(&self.features, X86VectorPolicy::ZMM);
        if needed == 512 {
            zmm.narrow_zmm = true;
            return zmm;
        }
        let chosen = self.ymm_policy(cx, component, needed == 256);
        if self.policy.ymm || !self.allow_zmm {
            return chosen;
        }
        // A target intrinsic of 512 bits is better whole, whatever the rest costs.
        let forced = target_intrinsic_bits(cx, component) >= 512;
        let mut wide = false;
        for &operation in component {
            for ty in vector_types(cx, operation) {
                let bits = u64::from(element_bits(&ty)) * vector(&ty).unwrap().0;
                if !bits.is_multiple_of(512) && !legal_bits(bits as u32, true, false) {
                    return chosen;
                }
            }
            wide = wide || widest_bits(cx, operation) >= 512;
            if misfit(cx, operation, &zmm) {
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
        // A full-width gather and operation followed by scalar stores delays the first stores
        // from either half, even where packing cuts Ir.
        if !forced
            && self.split_gather_lane_stores
            && component
                .iter()
                .any(|&op| cx.context.opcode(op) == GenericOp::Gather.id())
            && stores_all_lanes(cx, component)
        {
            return chosen;
        }
        zmm
    }
}

/// Whether `operation` has no form in a graph of the YMM or ZMM pieces of `policy`: none for its
/// vectors of 512 bits with ZMM pieces or of 256 bits, none on halves or quarters of them
/// (`narrow_lanes()`), nor lane by lane.
pub(super) fn misfit(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    policy: &X86VectorLegalization,
) -> bool {
    let widest = widest_bits(cx, operation);
    let features = &policy.features;
    let needs = intrinsic_needs(cx, operation, features);
    if 0 < needs && needs <= if policy.policy.zmm { 512 } else { 256 } {
        return false; // As it is, or split (`narrow_target_intrinsics()`).
    }
    if policy.policy.zmm && widest >= 512 {
        if zmm_operation(cx, operation, features) {
            return false;
        }
        if policy.narrow_zmm
            && (abi_boundary(cx, operation)
                || (cx.context.opcode(operation) == GenericOp::Gather.id()
                    && gather_zmm_legal(cx.context, operation, features))
                // Only the sign extensions are rewritten. They materialize their masks with
                // chunk-local compares.
                || mask_compare(cx, operation, features))
        {
            return false;
        }
        return policy.narrow_lanes(cx, operation).is_none() && !rejects(policy, cx, operation);
    }
    if widest < 256 {
        return false;
    }
    let ymm = X86VectorLegalization::new(features, X86VectorPolicy::YMM);
    if !features.contains(FeatureAVX2) {
        let has_form = avx_operation(cx, operation, features)
            || abi_boundary(cx, operation)
            || rejects(&ymm, cx, operation);
        return !has_form;
    }
    let has_form = ymm_operation(cx, operation, features)
        || policy.narrow_zmm && abi_boundary(cx, operation)
        || ymm.narrow_lanes(cx, operation).is_some()
        || rejects(&ymm, cx, operation);
    !has_form
}

/// The narrowest pieces, in bits, that `narrow_target_intrinsics()` can split the target intrinsic
/// `operation` for; 0 for any other operation. One that moves lanes across the register, as
/// `vpermt2ps` and `vcompressps` do, needs its whole vectors, and so does one whose form of half
/// the width the target does not have.
pub(super) fn intrinsic_needs(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> u64 {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return 0;
    }
    if let Some(parts) = super::compress_expand::compress_expand(cx.context, operation) {
        return u64::from(super::compress_expand::vector_bits(&parts.ty));
    }
    let name = cx.callee_name(operation).unwrap_or_default();
    if !name.starts_with("llvm.x86.") {
        return 0;
    }
    if pmadd_lanes(&name).is_some()
        || mask_bits(&name).is_some()
        || super::vector_masks::mask_lanes(&name).is_some()
    {
        return 128;
    }
    if is_wide_intrinsic(&name) {
        return if splits_to_generic(&name, features) {
            128
        } else {
            256
        };
    }
    if let Some(intrinsic) = super::simd_intrinsics::simd_intrinsic(&name) {
        return u64::from(narrowest_simd_form(
            cx.context, operation, &name, intrinsic, features,
        ));
    }
    widest_bits(cx, operation)
}

/// The pieces a graph cannot do without, 512 or 256 bits, else 128: those that hold the vectors a
/// function boundary passes in one register (`touches_wide_abi_vector()`), what a target intrinsic
/// needs (`intrinsic_needs()`), and the vectors that join the graph to another one it was cut from
/// (`cut_misfits()`).
pub(super) fn needed_bits(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    component: &[OperationId],
    arguments: &[ValueId],
) -> u64 {
    let mut needed = component
        .iter()
        .map(|&operation| operation_needs(policy, cx, operation))
        .fold(128, u64::max);
    for bits in [512, 256] {
        if needed < bits && touches_wide_abi_vector(cx, component, arguments, bits) {
            needed = bits;
        }
    }
    if needed > 256 && !policy.allow_zmm {
        return 256;
    }
    if needed > 128 && !policy.features.contains(FeatureAVX) {
        return 128;
    }
    needed.min(512)
}

/// `needed_bits()` of one operation.
pub(super) fn operation_needs(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> u64 {
    let mut needed = intrinsic_needs(cx, operation, &policy.features);
    let bridges = &policy.cuts.bridges;
    if bridges.is_empty() {
        return needed;
    }
    for value in operation_values(cx, operation) {
        let crosses = shared_vector(cx, value)
            && (matchers::defining_op(cx.context, value).is_some_and(|o| bridges.contains(&o))
                || cx.context.value(value).uses().iter().any(|&use_| {
                    matches!(cx.context.operand(use_).owner,
                        crate::ir::OperandOwner::Operation(user) if bridges.contains(&user))
                }));
        if crosses {
            let ty = cx.value_type(value);
            needed = needed.max(u64::from(element_bits(&ty)) * vector(&ty).expect("a vector").0);
        }
    }
    needed
}

/// The results of `operation` and the values of all its operands.
pub(super) fn operation_values(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> Vec<ValueId> {
    let data = cx.context.operation(operation);
    let operands = data.operands().iter();
    data.results()
        .iter()
        .copied()
        .chain(operands.filter_map(|&o| cx.context.operand(o).value))
        .collect()
}

/// Whether a wide vector is consumed exclusively by scalar lane stores (Python
/// `_stores_all_lanes`).
fn stores_all_lanes(cx: &RewriteContext<'_, ()>, component: &[OperationId]) -> bool {
    let value_of = |operation: OperationId, index: usize| {
        cx.context
            .operand(cx.context.operation(operation).operands()[index])
            .value
            .expect("an operand value")
    };
    let mut seen: crate::hash::HashSet<ValueId> = crate::hash::HashSet::default();
    for &operation in component {
        if cx.context.opcode(operation) != GenericOp::ExtractElement.id() {
            continue;
        }
        let vector_value = value_of(operation, 0);
        if !seen.insert(vector_value) {
            continue;
        }
        let ty = cx.value_type(vector_value);
        let lanes = vector(&ty).expect("a vector").0;
        let mask_lanes =
            matches!(&ty, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1));
        if mask_lanes || lane_only(&ty) || u64::from(element_bits(&ty)) * lanes < 512 {
            continue;
        }
        let uses = cx.context.value(vector_value).uses();
        if (uses.len() as u64) < lanes {
            continue;
        }
        let mut found: crate::hash::HashSet<i128> = crate::hash::HashSet::default();
        let mut complete = true;
        for &use_ in uses {
            let crate::ir::OperandOwner::Operation(extract) = cx.context.operand(use_).owner else {
                complete = false;
                break;
            };
            if cx.context.opcode(extract) != GenericOp::ExtractElement.id() {
                complete = false;
                break;
            }
            let lane = matchers::int_constant(cx.context, value_of(extract, 1))
                .and_then(|c| i128::try_from(c).ok());
            let element = cx.context.operation(extract).results()[0];
            let store = {
                let uses = cx.context.value(element).uses();
                match uses {
                    [only] => match cx.context.operand(*only).owner {
                        crate::ir::OperandOwner::Operation(o) => Some(o),
                        _ => None,
                    },
                    _ => None,
                }
            };
            let Some(lane) = lane.filter(|&l| 0 <= l && l < i128::from(lanes)) else {
                complete = false;
                break;
            };
            if !store.is_some_and(|s| {
                cx.context.opcode(s) == GenericOp::Store.id() && value_of(s, 0) == element
            }) {
                complete = false;
                break;
            }
            found.insert(lane);
        }
        if complete && found.len() as u64 == lanes {
            return true;
        }
    }
    false
}

/// Split each PMADDWD intrinsic wider than the pieces vector legalization gives its graph into
/// intrinsics of their width (`narrow_word_intrinsic()`): `word_product_rule()` makes the widest
/// form the target has, and a graph with an operation that has no form of that width takes
/// narrower pieces. The same for the sign bits of a 512-bit mask (`narrow_mask_bits()`), the
/// lanes of one from an integer's bits (`narrow_mask_lanes()`), the 512-bit PCLMUL and ternary
/// logic of a graph without ZMM pieces (`split_wide_intrinsic()`), and the 512-bit ones of
/// `simd_intrinsic()` (`split_simd_intrinsic()`). A target intrinsic is otherwise legal or an
/// error.
pub fn narrow_target_intrinsics(
    cx: &mut RewriteContext<'_, ()>,
    policy: &mut X86VectorLegalization,
) -> Result<bool, String> {
    let mut changed = super::vector_cuts::cut_misfits(cx, policy);
    let policy = &*policy;
    for (component, arguments) in vector_components(cx, &policy.cuts.bridges) {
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
            if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
                continue;
            }
            let name = cx.callee_name(operation).unwrap_or_default();
            if pmadd_lanes(&name).is_some() {
                changed |= narrow_word_intrinsic(cx, operation, widest);
            } else if mask_bits(&name).is_some() && widest < 16 {
                narrow_mask_bits(cx, operation);
                changed = true;
            } else if super::vector_masks::mask_lanes(&name)
                .is_some_and(|(width, lanes)| widest as u32 * 32 < width * lanes)
            {
                narrow_mask_lanes(cx, operation);
                changed = true;
            } else if is_wide_intrinsic(&name) && widest < 16 {
                split_wide_intrinsic(cx, &policy.features, operation)?;
                changed = true;
            } else if (widest < 16
                && super::wide_intrinsics::split_simd_intrinsic(cx, operation, widest as u32)?)
                || (widest < 8
                    && super::wide_intrinsics::split_lane_local_ymm(
                        cx,
                        &policy.features,
                        operation,
                    )?)
            {
                changed = true;
            } else if widest < 16
                && narrow_masked(cx, operation)
                && !super::call_rewrites::has_narrow_masked_moves(&policy.features)
            {
                // These specialized constant masks need ZMM without VL.
                crate::isel::masked_memory::expand_constant_masked(cx, operation)?;
                changed = true;
            }
        }
    }
    Ok(changed)
}

/// A byte or word masked access, including the constant masks formed by
/// `x86/masked_byte_gather.rs`.
fn narrow_masked(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    if !matches!(
        masked_kind(cx, operation),
        Some(MaskedKind::Load | MaskedKind::Store)
    ) {
        return false;
    }
    crate::isel::masked_memory::masked_parts(cx, operation)
        .is_ok_and(|parts| element_bits(&parts.ty) < 32)
}

/// The `movmsk` of the 128 bits of the mask `mask` of `width`-bit lanes from lane `first` on, an
/// `i32`.
fn chunk_bits(
    cx: &mut RewriteContext<'_, ()>,
    anchor: OperationId,
    mask: ValueId,
    width: u32,
    first: u64,
) -> ValueId {
    let (movmsk, operand_type) = X86MaskTarget::movmsk_of(width).expect("a movmsk");
    let per_chunk = u64::from(128 / width);
    let indices: Vec<String> = (0..per_chunk)
        .map(|i| format!("i32 {}", first + i))
        .collect();
    let chunk_type = LlvmType::Vector {
        count: per_chunk,
        scalable: false,
        element: Box::new(LlvmType::Integer(width)),
    };
    let poison = build_poison(cx.context, cx.function, &cx.value_type(mask));
    let lanes = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            LlvmType::Vector {
                count: per_chunk,
                scalable: false,
                element: Box::new(LlvmType::Integer(32)),
            },
            format!("<{}>", indices.join(", ")),
        ),
    );
    let block = cx.block_of(anchor);
    let mut chunk = cx.build_value(
        block,
        GenericOp::ShuffleVector,
        &chunk_type,
        &[mask, poison, lanes],
        Plain,
    );
    if cx.value_type(chunk) != operand_type {
        chunk = cx.build_value(
            block,
            GenericOp::Bitcast,
            &operand_type,
            &[chunk],
            crate::mir::generic::Cast::new(),
        );
    }
    builtin_with(
        cx,
        anchor,
        movmsk,
        &LlvmType::Integer(32),
        vec![chunk],
        true,
    )
}

/// The lanes of a mask from the bits of an integer (`MASK_LANES`) for a graph whose pieces are
/// narrower, as LLVM expands a `bitcast` to `<N x i1>` without mask registers: the integer's bytes
/// spread over the lanes, byte `i / 8` in lane `i`, each lane's bit `i % 8` tested by an `and` and
/// a compare, which is extended to the lane width. An integer of up to 16 bits is extended first:
/// no register holds a vector of its bytes.
fn narrow_mask_lanes(cx: &mut RewriteContext<'_, ()>, operation: OperationId) {
    let name = cx.callee_name(operation).unwrap_or_default();
    let (width, lanes) = super::vector_masks::mask_lanes(&name).expect("a MASK_LANES intrinsic");
    let lanes = u64::from(lanes);
    let block = cx.block_of(operation);
    let mut source = cx.call_arguments(operation)[0];
    let vector = |count: u64, element: LlvmType| LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    };
    if lanes < 32 {
        source = cx.build_value(
            block,
            GenericOp::Zext,
            LlvmType::Integer(32),
            &[source],
            crate::mir::generic::Cast::new(),
        );
    }
    let byte_vector = vector((lanes / 8).max(4), LlvmType::Integer(8));
    let lane_bytes = vector(lanes, LlvmType::Integer(8));
    let bytes_of = cx.build_value(
        block,
        GenericOp::Bitcast,
        &byte_vector,
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let poison = build_poison(cx.context, cx.function, &byte_vector);
    let indices: Vec<String> = (0..lanes).map(|i| format!("i32 {}", i / 8)).collect();
    let spread_mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(lanes, LlvmType::Integer(32)),
            format!("<{}>", indices.join(", ")),
        ),
    );
    let spread = cx.build_value(
        block,
        GenericOp::ShuffleVector,
        &lane_bytes,
        &[bytes_of, poison, spread_mask],
        Plain,
    );
    let bit_lanes: Vec<String> = (0..lanes)
        .map(|i| format!("i8 {}", i8::from_ne_bytes([1u8 << (i % 8)])))
        .collect();
    let bits = build_constant(
        cx.context,
        cx.function,
        &Const::Text(lane_bytes.clone(), format!("<{}>", bit_lanes.join(", "))),
    );
    let tested = cx.build_value(
        block,
        GenericOp::And,
        &lane_bytes,
        &[spread, bits],
        crate::mir::generic::BinOp::new(),
    );
    let compare = cx.build_value(
        block,
        GenericOp::Icmp,
        vector(lanes, LlvmType::Integer(1)),
        &[tested, bits],
        crate::mir::generic::Compare::new(crate::mir::generic::Predicate::Eq),
    );
    let mut result = cx.build_value(
        block,
        GenericOp::Sext,
        &lane_bytes,
        &[compare],
        crate::mir::generic::Cast::new(),
    );
    if width > 8 {
        result = cx.build_value(
            block,
            GenericOp::Sext,
            vector(lanes, LlvmType::Integer(width)),
            &[result],
            crate::mir::generic::Cast::new(),
        );
    }
    replace_pure(cx.context, operation, result);
}

/// The sign bits of a 512-bit mask (`MASK_BITS`) from the `movmsk` of each 128-bit chunk, as
/// mask lowering takes them (`sign_bits()` in `isel/vector_masks.rs`), for a graph without ZMM
/// pieces: each pair joined in 32 bits first, `movmsk(lo) | movmsk(hi) << lanes`, which
/// `R_JOIN_MOVMSK_PAIRS` makes one `movmsk` of 256 bits where the graph has YMM pieces, then the
/// pairs shifted into place.
fn narrow_mask_bits(cx: &mut RewriteContext<'_, ()>, operation: OperationId) {
    let name = cx.callee_name(operation).unwrap_or_default();
    let (width, bits) = mask_bits(&name).expect("a MASK_BITS intrinsic");
    let mask = cx.call_arguments(operation)[0];
    let block = cx.block_of(operation);
    let per_chunk = u64::from(128 / width);
    let i32 = LlvmType::Integer(32);
    let result_type = LlvmType::Integer(bits);
    let mut result: Option<ValueId> = None;
    for (pair, first) in (0..u64::from(512 / width))
        .step_by(2 * per_chunk as usize)
        .enumerate()
    {
        let upper = chunk_bits(cx, operation, mask, width, first + per_chunk);
        let amount = build_iconst(cx.context, cx.function, &i32, per_chunk as i128);
        let high = cx.build_value(
            block,
            GenericOp::Shl,
            &i32,
            &[upper, amount],
            crate::mir::generic::BinOp::new(),
        );
        let lower = chunk_bits(cx, operation, mask, width, first);
        let mut part = cx.build_value(
            block,
            GenericOp::Or,
            &i32,
            &[lower, high],
            crate::mir::generic::BinOp::new(),
        );
        if bits != 32 {
            let op = if bits > 32 {
                GenericOp::Zext
            } else {
                GenericOp::Trunc
            };
            part = cx.build_value(
                block,
                op,
                &result_type,
                &[part],
                crate::mir::generic::Cast::new(),
            );
        }
        if pair > 0 {
            let shift = build_iconst(
                cx.context,
                cx.function,
                &result_type,
                (2 * per_chunk * pair as u64) as i128,
            );
            part = cx.build_value(
                block,
                GenericOp::Shl,
                &result_type,
                &[part, shift],
                crate::mir::generic::BinOp::new(),
            );
        }
        result = Some(match result {
            None => part,
            Some(result) => cx.build_value(
                block,
                GenericOp::Or,
                &result_type,
                &[result, part],
                crate::mir::generic::BinOp::new(),
            ),
        });
    }
    replace_pure(cx.context, operation, result.expect("a part"));
}
