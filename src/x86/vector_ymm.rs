//! 256-bit (YMM) pieces for vector legalization with AVX2 (Python's `_ymm_policy()`,
//! `_ymm_operation()`, `_cost()` and the YMM `narrow_lanes()` in `x86/isel/vector_legalize.py`).
use super::features::{FeatureAVX2, FeatureAVX512, FeatureVLX, Features};
use super::shuffle_plan::{Plan, cost as plan_cost, lane_splat, plan_shuffle, price as plan_price};
use super::vector_actions::{X86VectorLegalization, mask_compare, native_intrinsic};
use super::vector_policy::{X86VectorPolicy, element_bits, lane_only, narrowing_permute};
use super::vector_zmm::{intrinsic_needs, misfit, target_intrinsic_bits, widest_bits};
use crate::ir::{OperationId, ValueId};
use crate::isel::masked_memory::{MaskedKind, masked_kind};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_components::is_constant_operation;
use crate::isel::vector_legalize::{VectorPolicy, lane_intrinsic, rejects};
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType, Type};

const FLAG_NNEG: u32 = 16;

const YMM_LANEWISE: [GenericOp; 23] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Shl,
    GenericOp::Lshr,
    GenericOp::Ashr,
    GenericOp::Fadd,
    GenericOp::Fsub,
    GenericOp::Fmul,
    GenericOp::Fdiv,
    GenericOp::Fneg,
    GenericOp::Freeze,
    GenericOp::Load,
    GenericOp::Store,
    GenericOp::Udiv,
    GenericOp::Sdiv,
    GenericOp::Urem,
    GenericOp::Srem,
    GenericOp::Undef,
    GenericOp::Poison,
];
const YMM_CONVERSIONS: [GenericOp; 9] = [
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

fn vector_value(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<LlvmType> {
    if cx.context.value(value).ty == Type::State {
        return None;
    }
    let ty = cx.value_type(value);
    vector(&ty).is_some().then_some(ty)
}

/// Conversions with a 256-bit form; unsigned ones natively with AVX-512F/VL.
fn ymm_conversion(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let name = GenericOp::from_id(cx.context.opcode(operation)).unwrap();
    let unsigned_native = features.contains(FeatureAVX512) && features.contains(FeatureVLX);
    if name == GenericOp::Fptoui && !unsigned_native {
        return false;
    }
    let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
    let result = cx.value_type(cx.result(operation));
    let (Some((source_lanes, s)), Some((result_lanes, r))) = (vector(&source), vector(&result))
    else {
        return false;
    };
    if lane_only(&source)
        || lane_only(&result)
        || *s == LlvmType::Integer(1)
        || *r == LlvmType::Integer(1)
        || source_lanes != result_lanes
    {
        return false;
    }
    let (narrow, wide) = if element_bits(&source) <= element_bits(&result) {
        (&source, &result)
    } else {
        (&result, &source)
    };
    if element_bits(narrow) == element_bits(wide) {
        let (integer, floating) = if matches!(name, GenericOp::Fptosi | GenericOp::Fptoui) {
            (&result, &source)
        } else {
            (&source, &result)
        };
        return matches!(
            name,
            GenericOp::Sitofp | GenericOp::Uitofp | GenericOp::Fptosi | GenericOp::Fptoui
        ) && vector(integer).is_some_and(|(_, e)| *e == LlvmType::Integer(32))
            && vector(floating).is_some_and(|(_, e)| *e == LlvmType::Float);
    }
    match name {
        GenericOp::Zext | GenericOp::Sext | GenericOp::Trunc => {
            matches!((s, r), (LlvmType::Integer(_), LlvmType::Integer(_)))
        }
        GenericOp::Fpext => *s == LlvmType::Float && *r == LlvmType::Double,
        GenericOp::Fptrunc => *s == LlvmType::Double && *r == LlvmType::Float,
        GenericOp::Sitofp | GenericOp::Uitofp => {
            let nneg = matches!(matchers::generic(cx.context, operation), GenericProps::Cast(c) if c.flags.0 & FLAG_NNEG != 0);
            (name == GenericOp::Sitofp || nneg || unsigned_native)
                && *s == LlvmType::Integer(32)
                && *r == LlvmType::Double
        }
        GenericOp::Fptosi | GenericOp::Fptoui => {
            *s == LlvmType::Double && *r == LlvmType::Integer(32)
        }
        _ => false,
    }
}

/// The lanes of each result piece of a shuffle whose values are whole pieces of `piece_bits`
/// bits, where each such piece is a column of a transpose; none for any other shuffle.
fn column_lanes(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    piece_bits: u32,
) -> Option<u64> {
    let result = cx.value_type(cx.result(operation));
    let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
    let mask = matchers::vector_mask(cx.context, cx.result(operation))?;
    let ((result_lanes, r), (source_lanes, _)) = (vector(&result)?, vector(&source)?);
    if *r == LlvmType::Integer(1) {
        return None;
    }
    let lanes = u64::from(piece_bits / element_bits(&result));
    if lanes < 2 || result_lanes % lanes != 0 || source_lanes % lanes != 0 {
        return None;
    }
    for first in (0..result_lanes).step_by(lanes as usize) {
        let chunk = &mask[first as usize..(first + lanes) as usize];
        if chunk.iter().any(Option::is_none) {
            return None;
        }
        let pieces: crate::hash::HashSet<usize> =
            chunk.iter().flatten().map(|l| l / lanes as usize).collect();
        let positions: crate::hash::HashSet<usize> =
            chunk.iter().flatten().map(|l| l % lanes as usize).collect();
        if pieces.len() as u64 != lanes || positions.len() != 1 {
            return None;
        }
    }
    Some(lanes)
}

fn whole_ymm(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
    let ty = cx.value_type(value);
    vector(&ty).is_some_and(|(count, _)| u64::from(element_bits(&ty)) * count == 256)
}

/// Whether `operation` puts a scalar into lane 0 of an undefined 256-bit vector.
fn broadcast_source(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    if cx.context.opcode(operation) != GenericOp::InsertElement.id() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    whole_ymm(cx, cx.result(operation))
        && matchers::is_undef_or_poison(cx.context, inputs[0])
        && matchers::int_constant(cx.context, inputs[2])
            .is_some_and(|n| *n == num_bigint::BigInt::from(0))
}

/// Whether `operation` repeats lane 0 of such an insert in all lanes of a 256-bit vector (the
/// one-lane splats of `lane_splat()` are not recognized).
fn broadcast(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    if cx.context.opcode(operation) != GenericOp::ShuffleVector.id()
        || !whole_ymm(cx, cx.result(operation))
    {
        return false;
    }
    let source = matchers::data_inputs(cx.context, operation)[0];
    let Some(mask) = matchers::vector_mask(cx.context, cx.result(operation)) else {
        return false;
    };
    if mask.iter().all(|l| matches!(l, None | Some(0)))
        && matchers::defining_op(cx.context, source).is_some_and(|o| broadcast_source(cx, o))
    {
        return true;
    }
    let ty = cx.value_type(source);
    vector(&ty).is_some_and(|(count, _)| lane_splat(&mask, element_bits(&ty), count).is_some())
}

/// Whether `operation` has a selection for YMM pieces.
/// `element_bits()` of `ty`, or None for a lane no X86 register holds (Python's
/// `_register_lane_bits`).
fn register_lane_bits(ty: &LlvmType) -> Option<u32> {
    let LlvmType::Vector {
        element, scalable, ..
    } = ty
    else {
        return None;
    };
    if *scalable {
        return None;
    }
    match **element {
        LlvmType::Float => Some(32),
        LlvmType::Double => Some(64),
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => Some(bits),
        LlvmType::Pointer { address_space: 0 } => Some(64),
        _ => None,
    }
}

pub(super) fn ymm_operation(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let opcode = cx.context.opcode(operation);
    let Some(name) = GenericOp::from_id(opcode) else {
        return false;
    };
    if YMM_LANEWISE.contains(&name)
        || is_constant_operation(opcode)
        || matches!(name, GenericOp::Gather | GenericOp::Scatter)
    {
        return true;
    }
    if matches!(name, GenericOp::Icmp | GenericOp::Fcmp) {
        return mask_compare(cx, operation, features);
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
            .is_some_and(|source| mask_compare(cx, source, features))
    {
        return true;
    }
    if YMM_CONVERSIONS.contains(&name) {
        return ymm_conversion(cx, operation, features);
    }
    if matches!(
        name,
        GenericOp::Bitcast | GenericOp::Ptrtoint | GenericOp::Inttoptr
    ) {
        let input = matchers::data_inputs(cx.context, operation)[0];
        let result = cx.result(operation);
        let (a, b) = (cx.value_type(result), cx.value_type(input));
        // Lanes of other widths (`<2 x i128>`) are no YMM lanes.
        let same = vector(&a).is_some()
            && vector(&b).is_some()
            && register_lane_bits(&b).is_some()
            && register_lane_bits(&a) == register_lane_bits(&b);
        return same
            || (name == GenericOp::Bitcast && vector(&a).is_some() && vector(&b).is_some());
    }
    if name == GenericOp::BuiltinCall
        && matches!(
            masked_kind(cx, operation),
            Some(MaskedKind::Load | MaskedKind::Store)
        )
    {
        return true;
    }
    if name == GenericOp::BuiltinCall {
        if let Some(parts) = super::compress_expand::compress_expand(cx.context, operation) {
            return super::compress_expand::vector_bits(&parts.ty) == 256
                && super::compress_expand::compress_expand_legal(&parts, features);
        }
        let target = cx.callee_name(operation).unwrap_or_default();
        if let Some(intrinsic) = super::simd_intrinsics::simd_intrinsic(&target) {
            // One of 512 bits becomes two of 256 (`split_simd_intrinsic()`).
            return intrinsic.bits == 256
                || (intrinsic.bits == 512
                    && intrinsic.narrower.as_deref().is_some_and(|narrower| {
                        super::simd_intrinsics::simd_intrinsic(narrower)
                            .expect("a SIMD intrinsic")
                            .supported(features)
                    }));
        }
        if let Some(lanes) = super::integer_multiply::pmadd_lanes(&target) {
            // One of ZMM registers becomes two of YMM ones (`narrow_target_intrinsics()`).
            return lanes == 8 || lanes == 16;
        }
        if super::vector_masks::mask_bits(&target).is_some() {
            return true; // The `movmsk` of its pieces.
        }
        if super::vector_masks::mask_lanes(&target).is_some() {
            return true; // Compares of its pieces (`narrow_mask_lanes()`).
        }
        if target.starts_with("llvm.x86.") {
            // An AVX2 intrinsic of 256 bits is its YMM instruction.
            return target.starts_with("llvm.x86.avx2.") || target.ends_with(".256");
        }
        if target.starts_with("llvm.vector.reduce.") {
            let kind = target.split('.').nth(3).unwrap_or("");
            return ["add", "and", "or", "xor"].contains(&kind)
                && cx.call_arguments(operation).iter().all(|&v| {
                    vector_value(cx, v)
                        .is_some_and(|t| matches!(vector(&t), Some((_, LlvmType::Integer(_)))))
                });
        }
        return lane_intrinsic(&target).is_some()
            && native_intrinsic(cx, operation, &target, features);
    }
    if name == GenericOp::ShuffleVector {
        return broadcast(cx, operation)
            || shuffle_plans(cx, operation, features, 256).is_some()
            || column_lanes(cx, operation, 256).is_some()
            || narrowing_permute(
                &cx.value_type(cx.result(operation)),
                &cx.value_type(first.expect("a shuffled vector")),
                features,
            );
    }
    matches!(name, GenericOp::InsertElement | GenericOp::ExtractElement)
}

/// Whether `operation` has a selection for YMM pieces with AVX but not AVX2, whose YMM instructions
/// work on floating-point lanes only, besides memory accesses, moves and what takes halves apart or
/// joins them.
pub(super) fn avx_operation(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    let opcode = cx.context.opcode(operation);
    if is_constant_operation(opcode) {
        return true;
    }
    let floating = || {
        vector_types(cx, operation).iter().all(|ty| {
            vector(ty).is_some_and(|(_, e)| matches!(e, LlvmType::Float | LlvmType::Double))
        })
    };
    match GenericOp::from_id(opcode) {
        Some(GenericOp::Load | GenericOp::Store | GenericOp::Freeze) => true,
        Some(
            GenericOp::Fadd | GenericOp::Fsub | GenericOp::Fmul | GenericOp::Fdiv | GenericOp::Fneg,
        ) => floating(),
        Some(GenericOp::ExtractElement | GenericOp::Bitcast) => {
            ymm_operation(cx, operation, features)
        }
        Some(GenericOp::Fpext | GenericOp::Fptrunc | GenericOp::Sitofp | GenericOp::Fptosi) => {
            ymm_conversion(cx, operation, features)
        }
        Some(GenericOp::BuiltinCall) => {
            let target = cx.callee_name(operation).unwrap_or_default();
            let stem = target.strip_prefix("llvm.").unwrap_or(&target);
            intrinsic_needs(cx, operation, features) == 256
                || (floating()
                    && matches!(stem.split('.').next(), Some("sqrt" | "fabs" | "arithmetic"))
                    && ymm_operation(cx, operation, features))
        }
        _ => false,
    }
}

pub(super) fn vector_types(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Vec<LlvmType> {
    let mut inputs = matchers::data_inputs(cx.context, operation);
    if cx.context.opcode(operation) == GenericOp::ShuffleVector.id() {
        inputs.truncate(2);
    }
    cx.context
        .operation(operation)
        .results()
        .iter()
        .copied()
        .chain(inputs)
        .filter_map(|v| vector_value(cx, v))
        .filter(|t| vector(t).is_some_and(|(_, e)| *e != LlvmType::Integer(1)) && !lane_only(t))
        .collect()
}

/// A shuffle builds each result piece from the source pieces its lanes come from: on XMM pieces
/// the plans of its 128-bit chunks, of which an undefined one is free, else one instruction per
/// piece. Narrowed, it works on 128-bit chunks, takes each 256-bit source piece its mask reads
/// apart, and puts each 256-bit result piece together; a splat of one lane of a wide vector reads
/// one piece of it, not all.
fn shuffle_cost(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> u64 {
    let result = cx.value_type(cx.result(operation));
    let source = cx.value_type(matchers::data_inputs(cx.context, operation)[0]);
    let result_pieces = policy.pieces(&result).len() as u64;
    let narrowed = narrow_lanes(policy, cx, operation).is_some();
    if !narrowed {
        if let Some(lanes) = column_lanes(cx, operation, if policy.policy.ymm { 256 } else { 128 })
        {
            // A transpose tree has log2(lanes) levels, which the columns of one transpose share:
            // that many instructions per column piece.
            return result_pieces * u64::from(lanes.ilog2());
        }
        if policy.policy.ymm || policy.policy.zmm || broadcast(cx, operation) {
            return result_pieces;
        }
    }
    let mask = matchers::vector_mask(cx.context, cx.result(operation)).unwrap_or_default();
    let width = element_bits(&source);
    let bits = u64::from(width);
    if mask.is_empty() || ![8, 16, 32, 64].contains(&bits) {
        return result_pieces;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    // One without a plan takes at least a shift or mask of each input and an `or`.
    let shuffles: u64 = chunk_plans(cx, &mask, &inputs[..2], width, &policy.features)
        .iter()
        .map(|plan| plan.as_ref().map_or(3, |plan| u64::from(plan_cost(plan))))
        .sum();
    if !narrowed {
        return shuffles;
    }
    let (source_lanes, _) = vector(&source).unwrap();
    let piece_lanes = policy
        .pieces(&source)
        .iter()
        .filter_map(|t| vector(t).map(|(c, _)| c))
        .max()
        .unwrap_or(1);
    let read: crate::hash::HashSet<(u64, u64)> = mask
        .iter()
        .flatten()
        .map(|&lane| {
            (
                lane as u64 / source_lanes,
                lane as u64 % source_lanes / piece_lanes,
            )
        })
        .collect();
    let wide_source = if bits * piece_lanes >= 256 {
        read.len() as u64
    } else {
        0
    };
    let result_bits = u64::from(element_bits(&result)) * vector(&result).unwrap().0;
    shuffles + wide_source + if result_bits >= 256 { result_pieces } else { 0 }
}

/// The lanes a lane-wise operation or a shuffle on a vector of 256 bits or more that has no
/// 256-bit form works on at once, in chunks of 128 bits, with YMM pieces. With `narrow_zmm`, one on a
/// vector of 512 bits or more without a 512-bit form (`zmm_operation()`) works on chunks of 256 bits
/// where it has a form for those, else of 128.
pub fn narrow_lanes(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> Option<u64> {
    if !policy.policy.ymm {
        return None;
    }
    let wide = policy.policy.zmm && widest_bits(cx, operation) >= 512;
    if wide
        && (!policy.narrow_zmm || super::vector_zmm::zmm_operation(cx, operation, &policy.features))
    {
        return None;
    }
    let name = GenericOp::from_id(cx.context.opcode(operation))?;
    let packed = super::vector_actions::PACKED_LANEWISE.contains(&name)
        || name == GenericOp::ShuffleVector
        || (name == GenericOp::BuiltinCall && {
            let target = cx.callee_name(operation).unwrap_or_default();
            lane_intrinsic(&target).is_some()
                && native_intrinsic(cx, operation, &target, &policy.features)
        });
    if !packed {
        return None;
    }
    let vectors = vector_types(cx, operation);
    // Legalization can widen the final piece. Count that padding too.
    let register_bits = |ty: &LlvmType| -> u64 {
        policy
            .pieces(ty)
            .iter()
            .filter_map(|piece| {
                let (n, _) = vector(piece)?;
                Some(n * u64::from(element_bits(piece)))
            })
            .sum()
    };
    let widest = vectors.iter().map(register_bits).max()?;
    if vectors.iter().any(lane_only) || widest < 256 {
        return None;
    }
    let native = ymm_operation(cx, operation, &policy.features);
    if native && !wide {
        return None;
    }
    if wide && native && name != GenericOp::ShuffleVector {
        let lanes = vectors
            .iter()
            .map(|t| u64::from(256 / element_bits(t)))
            .min()?;
        if vectors.iter().all(|t| {
            let width = u64::from(element_bits(t));
            [128, 256.min(width * vector(t).unwrap().0)].contains(&(width * lanes))
        }) {
            return Some(lanes);
        }
    }
    let lanes = vectors
        .iter()
        .map(|t| u64::from(128 / element_bits(t)))
        .min()?;
    if vectors
        .iter()
        .any(|t| register_bits(t) >= 256 && u64::from(element_bits(t)) * lanes != 128)
    {
        // A chunk of a wide vector would be less than a half, which no instruction takes out of
        // a YMM register.
        return None;
    }
    Some(lanes)
}

/// The instructions of the extraction `operation` with `policy`'s pieces, as x86 selection emits
/// them: one for the lane, and one for the 128-bit chunk that holds it, once per vector and chunk
/// (`chunks_taken`): `vextracti128` for the upper half of a YMM piece, `vextracti32x4` for a
/// quarter of a ZMM one above the first. The low 128 bits of a piece are read in place. None for a
/// lane not known or a vector whose lanes no register holds whole.
fn extract_cost(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    chunks_taken: &mut crate::hash::HashSet<(ValueId, u64)>,
) -> Option<u64> {
    let operands = matchers::data_inputs(cx.context, operation);
    let source = operands[0];
    let ty = cx.value_type(source);
    let LlvmType::Vector {
        count: lanes,
        element,
        ..
    } = &ty
    else {
        return None;
    };
    if **element == LlvmType::Integer(1) || lane_only(&ty) {
        return None;
    }
    let lane = u64::try_from(matchers::int_constant(cx.context, operands[1])?).ok()?;
    if lane >= *lanes {
        return None;
    }
    let bits = u64::from(element_bits(&ty));
    let mut start = 0;
    let mut found = None;
    for piece in policy.pieces(&ty) {
        let LlvmType::Vector { count, .. } = piece else {
            return None;
        };
        if lane < start + count {
            found = Some(count);
            break;
        }
        start += count;
    }
    let piece_bits = bits * found?;
    if piece_bits <= 128 {
        return Some(1);
    }
    let chunk = (lane - start) * bits / 128;
    if chunk == 0 {
        return Some(1);
    }
    let key = (source, (start * bits + chunk * 128) / 128);
    if !chunks_taken.insert(key) {
        return Some(1);
    }
    Some(2)
}

/// The instructions of `component` with `policy`'s pieces (Python's `_cost()`). A lane taken out
/// of a vector costs what `extract_cost()` says.
pub(super) fn cost(
    policy: &X86VectorLegalization,
    cx: &RewriteContext<'_, ()>,
    component: &[OperationId],
) -> u64 {
    let mut total = 0;
    let joined = if policy.policy.ymm {
        joined_movmsk_halves(cx, component)
    } else {
        crate::hash::HashSet::default()
    };
    let mut chunks_taken = crate::hash::HashSet::default();
    for &operation in component {
        if cx.context.opcode(operation) == GenericOp::ExtractElement.id()
            && let Some(cost) = extract_cost(policy, cx, operation, &mut chunks_taken)
        {
            total += cost;
            continue;
        }
        if is_constant_operation(cx.context.opcode(operation)) || joined.contains(&operation) {
            continue;
        }
        let types = vector_types(cx, operation);
        if types.is_empty() || rejects(policy, cx, operation) {
            continue;
        }
        if cx.context.opcode(operation) == GenericOp::Bitcast.id() && types.len() == 2 {
            continue; // Between vectors: the same register.
        }
        if cx.context.opcode(operation) == GenericOp::ShuffleVector.id() {
            // Legalization builds the columns of a transpose as trees, whatever plans there are.
            let bits = if policy.policy.zmm { 512 } else { 256 };
            let plans = if (policy.policy.ymm || policy.policy.zmm)
                && !broadcast(cx, operation)
                && column_lanes(cx, operation, bits).is_none()
            {
                shuffle_plans(cx, operation, &policy.features, bits)
            } else {
                None
            };
            total += match plans {
                None => shuffle_cost(policy, cx, operation),
                Some(plans) => plans.iter().map(|p| u64::from(plan_cost(p))).sum(),
            };
            continue;
        }
        let pieces: Vec<u64> = types
            .iter()
            .map(|t| policy.pieces(t).len() as u64)
            .collect();
        if policy.narrow_lanes(cx, operation).is_none() {
            total += pieces.iter().copied().max().unwrap();
            continue;
        }
        let chunks = types
            .iter()
            .map(|t| (u64::from(element_bits(t)) * vector(t).unwrap().0).div_ceil(128))
            .max()
            .unwrap();
        let wide: u64 = types
            .iter()
            .zip(&pieces)
            .filter(|(t, _)| u64::from(element_bits(t)) * vector(t).unwrap().0 >= 256)
            .map(|(_, c)| *c)
            .sum();
        total += chunks + wide;
    }
    total
}

fn legal_bits(bits: u64) -> bool {
    [32, 64, 128].contains(&bits)
}

/// A vector of more than `register / 2` and up to `register` bits, 256 or 512, which the calling convention
/// passes in a YMM or ZMM register.
fn wide_abi_vector(cx: &RewriteContext<'_, ()>, value: ValueId, register: u64) -> bool {
    let Some(ty) = vector_value(cx, value) else {
        return false;
    };
    let (count, element) = vector(&ty).unwrap();
    *element != LlvmType::Integer(1) && !lane_only(&ty) && {
        let bits = u64::from(element_bits(&ty)) * count;
        bits > register / 2 && bits <= register
    }
}

const ABI_CALLS: [GenericOp; 3] = [GenericOp::Call, GenericOp::InlineAsmCall, GenericOp::Invoke];

/// A call of a function that is no intrinsic, which passes its vectors as the calling convention
/// says, or inline assembly, which takes each in one register; or a member of a struct such a call or
/// the function returns or takes, which has a register of its own.
pub(super) fn abi_boundary(cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let is_call = |operation: OperationId| {
        ABI_CALLS
            .iter()
            .any(|o| o.id() == cx.context.opcode(operation))
    };
    if cx.context.opcode(operation) == GenericOp::InsertValue.id() {
        return true;
    }
    if cx.context.opcode(operation) == GenericOp::ExtractValue.id() {
        let mut source = matchers::data_inputs(cx.context, operation)[0];
        while matchers::matches(cx.context, source, &[GenericOp::ExtractValue]) {
            let extract = matchers::defining_op(cx.context, source).expect("an extract");
            source = matchers::data_inputs(cx.context, extract)[0];
        }
        return matchers::defining_op(cx.context, source).is_none_or(is_call);
    }
    is_call(operation)
}

/// Whether a vector of `register` bits, a YMM or ZMM value, crosses a function boundary.
///
/// Entry and exit arguments are part of the component even when a returned constant leaves it with
/// no operations.
pub(super) fn touches_wide_abi_vector(
    cx: &RewriteContext<'_, ()>,
    component: &[OperationId],
    arguments: &[ValueId],
    register: u64,
) -> bool {
    let (entry, exit) = (cx.function.entry(cx.context), cx.function.exit(cx.context));
    for &argument in arguments {
        let crate::ir::ValueProducer::Block(block) = cx.context.value(argument).owner else {
            panic!("a block argument")
        };
        if (Some(block) == entry || Some(block) == exit) && wide_abi_vector(cx, argument, register)
        {
            return true;
        }
    }
    component.iter().any(|&operation| {
        abi_boundary(cx, operation)
            && cx
                .context
                .operation(operation)
                .results()
                .iter()
                .copied()
                .chain(matchers::data_inputs(cx.context, operation))
                .any(|v| wide_abi_vector(cx, v, register))
    })
}

impl X86VectorLegalization {
    /// With AVX2, a graph takes YMM pieces where every operation on vectors of 256 bits or more
    /// keeps its data in its 128-bit half or converts between such a vector and one of at most
    /// 128 bits, goes lane by lane anyway, or works on 128-bit chunks of it, and where that costs
    /// less than 128-bit pieces. A graph that has `needed` of them (`needed_bits()`) takes YMM
    /// pieces whatever they cost, and with AVX alone only that or a target intrinsic makes it.
    pub(super) fn ymm_policy(
        &self,
        cx: &RewriteContext<'_, ()>,
        component: &[OperationId],
        needed: bool,
    ) -> X86VectorLegalization {
        let same = || X86VectorLegalization {
            allow_zmm: self.allow_zmm,
            ..X86VectorLegalization::new(&self.features, self.policy)
        };
        if self.policy.ymm {
            return same();
        }
        let ymm = X86VectorLegalization::new(&self.features, X86VectorPolicy::YMM);
        if needed {
            return ymm;
        }
        if !self.features.contains(FeatureAVX2)
            && (!self.features.contains(super::features::FeatureAVX)
                || target_intrinsic_bits(cx, component) != 256)
        {
            return same();
        }
        let mut wide = false;
        for &operation in component {
            for ty in vector_types(cx, operation) {
                let bits = u64::from(element_bits(&ty)) * vector(&ty).unwrap().0;
                if !bits.is_multiple_of(256) && !legal_bits(bits) {
                    return same();
                }
            }
            wide = wide || widest_bits(cx, operation) >= 256;
            if misfit(cx, operation, &ymm) {
                return same();
            }
        }
        if target_intrinsic_bits(cx, component) == 256 {
            // A target intrinsic of 256 bits is better whole.
            return ymm;
        }
        if !wide {
            return same();
        }
        if component
            .iter()
            .any(|&op| rejects(&ymm, cx, op) && !rejects(self, cx, op))
        {
            return same();
        }
        if cost(&ymm, cx, component) >= cost(self, cx, component) {
            return same();
        }
        ymm
    }
}

/// The two-input shuffles of pieces of `lanes` lanes that make a result piece, whose lanes `mask`
/// names in `inputs`. A piece reads the pieces in the order generic legalization gives them
/// (`isel/vector_legalize.rs`): the first it reads is the first input.
fn piece_steps(
    cx: &RewriteContext<'_, ()>,
    mask: &[Option<usize>],
    inputs: &[ValueId],
    lanes: usize,
) -> Vec<Vec<Option<usize>>> {
    let count = lanes_of_vector_ty(&cx.value_type(inputs[0])) as usize;
    let mut pieces: Vec<(ValueId, usize)> = Vec::new();
    let piece_mask: Vec<Option<usize>> = mask
        .iter()
        .map(|lane| {
            let lane = (*lane)?;
            let input = inputs[lane / count];
            if matchers::is_undef_or_poison(cx.context, input) {
                return None;
            }
            let piece = (input, lane % count / lanes);
            let position = pieces.iter().position(|p| *p == piece).unwrap_or_else(|| {
                pieces.push(piece);
                pieces.len() - 1
            });
            Some(lane % lanes + lanes * position)
        })
        .collect();
    fold_steps(&piece_mask, lanes)
}

/// The plans of a shuffle of `width`-bit lanes on XMM registers, without what takes wider
/// registers apart or puts them together; none for a shuffle without SSSE3 that has none.
fn chunk_plans(
    cx: &RewriteContext<'_, ()>,
    mask: &[Option<usize>],
    inputs: &[ValueId],
    width: u32,
    features: &Features,
) -> Vec<Option<Plan>> {
    let lanes = (128 / width) as usize;
    let mut plans = Vec::new();
    for chunk in mask.chunks(lanes) {
        let mut padded = chunk.to_vec();
        padded.resize(lanes, None);
        for step in piece_steps(cx, &padded, inputs, lanes) {
            plans.push(plan_shuffle(&step, width, features));
        }
    }
    plans
}

/// The price, as `plan_price()` counts, of a shuffle on 128-bit halves: one `vextracti128` per
/// upper source half it reads, the shuffles of the halves, and a `vinserti128` per 256-bit result
/// piece, of `lanes` lanes.
fn halves_price(
    cx: &RewriteContext<'_, ()>,
    mask: &[Option<usize>],
    inputs: &[ValueId],
    lanes: usize,
    features: &Features,
) -> u32 {
    let half = lanes / 2;
    let count = lanes_of_vector_ty(&cx.value_type(inputs[0])) as usize;
    let upper: crate::hash::HashSet<(usize, usize)> = mask
        .iter()
        .flatten()
        .filter(|&&lane| !matchers::is_undef_or_poison(cx.context, inputs[lane / count]))
        .map(|&lane| (lane / count, lane % count / half))
        .filter(|chunk| chunk.1 % 2 == 1)
        .collect();
    let shuffles: u32 = chunk_plans(cx, mask, inputs, 256 / lanes as u32, features)
        .iter()
        .flatten()
        .map(plan_price)
        .sum();
    2 * upper.len() as u32 + shuffles + 2 * (mask.len() / lanes) as u32
}

fn lanes_of_vector_ty(ty: &LlvmType) -> u64 {
    vector(ty).map_or(1, |(c, _)| c)
}

/// The masks of the two-input shuffles that generic legalization makes of a result piece reading
/// `mask`'s pieces: the first two pieces, then each further one into the lanes placed.
fn fold_steps(mask: &[Option<usize>], lanes: usize) -> Vec<Vec<Option<usize>>> {
    let count = mask.iter().flatten().map(|l| l / lanes).max().unwrap_or(0) + 1;
    if count <= 2 {
        return vec![mask.to_vec()];
    }
    let mut steps = vec![
        mask.iter()
            .map(|l| l.filter(|&l| l < 2 * lanes))
            .collect::<Vec<_>>(),
    ];
    for piece in 2..count {
        steps.push(
            mask.iter()
                .enumerate()
                .map(|(i, lane)| match lane {
                    None => None,
                    Some(l) if l / lanes > piece => None,
                    Some(l) if l / lanes == piece => Some(lanes + l % lanes),
                    Some(_) => Some(i),
                })
                .collect(),
        );
    }
    steps
}

/// The plans of a shuffle whose result and inputs are whole pieces of `bits` bits, 256 or 512, one
/// per result piece and for one that reads more than two pieces one per two-input shuffle of
/// `fold_steps()`, or none where a piece has no plan. For 256 bits also where a piece leaves its
/// upper half undefined (128-bit pieces serve what reads it better).
pub(super) fn shuffle_plans(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
    bits: u32,
) -> Option<Vec<Plan>> {
    let result_type = cx.value_type(cx.result(operation));
    let inputs = matchers::data_inputs(cx.context, operation);
    let inputs = &inputs[..2];
    let source_type = cx.value_type(inputs[0]);
    let mask = matchers::vector_mask(cx.context, cx.result(operation))?;
    let ((result_lanes, r), (count, _)) = (vector(&result_type)?, vector(&source_type)?);
    if *r == LlvmType::Integer(1) {
        return None;
    }
    let width = element_bits(&result_type);
    let whole = |lanes: u64| (u64::from(width) * lanes).is_multiple_of(bits.into());
    if !whole(result_lanes) || !whole(count) {
        return None;
    }
    let lanes = (bits / width) as usize;
    let mut plans = Vec::new();
    let mut folded = false;
    for chunk in mask.chunks(lanes) {
        let steps = piece_steps(cx, chunk, inputs, lanes);
        let last = steps.last().expect("a step");
        if bits == 256 && last[lanes / 2..].iter().all(Option::is_none) {
            // An undefined upper half: what reads it needs the lower half only, which 128-bit
            // pieces give, as a reduction tree's steps.
            return None;
        }
        folded = folded || steps.len() > 1;
        for step in steps {
            plans.push(plan_shuffle(&step, width, features)?);
        }
    }
    if bits == 256
        && (folded || width < 32)
        && halves_price(cx, &mask, inputs, lanes, features) <= plans.iter().map(plan_price).sum()
    {
        // 128-bit halves do better (`narrow_lanes()`), as the unpacks of bytes do for an
        // interleave of two vectors. Those of dwords share their steps within the halves in pairs
        // (the shared YMM interleaves rule).
        return None;
    }
    Some(plans)
}

/// The one operation reading `value`, if that is its only use.
fn only_reader(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<OperationId> {
    let uses = cx.context.value(value).uses();
    if uses.len() != 1 {
        return None;
    }
    match cx.context.operand(uses[0]).owner {
        crate::ir::OperandOwner::Operation(o) => Some(o),
        _ => None,
    }
}

/// The operations of `component` that a 256-bit `movmsk` replaces in `R_JOIN_MOVMSK_PAIRS`, once
/// its vector stays 256 bits: the shuffles taking the halves, the bitcasts between them and the
/// `movmsk` of each half but the low one's, which the new `movmsk` stands for.
fn joined_movmsk_halves(
    cx: &RewriteContext<'_, ()>,
    component: &[OperationId],
) -> crate::hash::HashSet<OperationId> {
    let members: crate::hash::HashSet<OperationId> = component.iter().copied().collect();
    let mut joined = crate::hash::HashSet::default();
    for &operation in component {
        if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
            continue;
        }
        let Some(&result) = cx.context.operation(operation).results().first() else {
            continue;
        };
        if cx.context.value(result).ty == Type::State {
            continue;
        }
        let mut user = only_reader(cx, result);
        if let Some(u) = user
            && cx.context.opcode(u) == GenericOp::Shl.id()
        {
            user = only_reader(cx, cx.result(u));
        }
        let Some(user) = user else { continue };
        if cx.context.opcode(user) != GenericOp::Or.id() {
            continue;
        }
        let inputs = matchers::data_inputs(cx.context, user);
        if inputs.len() != 2
            || !super::vector_legalize::movmsk_pair_exists(cx, inputs[0], inputs[1])
        {
            continue;
        }
        if Some(operation) != matchers::defining_op(cx.context, inputs[0]) {
            joined.insert(operation);
        }
        // The bitcast and the shuffles from the call's operand to the half.
        let mut value = cx.call_arguments(operation)[0];
        while let Some(producer) = matchers::defining_op(cx.context, value) {
            if !members.contains(&producer) {
                break;
            }
            let opcode = cx.context.opcode(producer);
            if opcode != GenericOp::Bitcast.id() && opcode != GenericOp::ShuffleVector.id() {
                break;
            }
            joined.insert(producer);
            let source = matchers::data_inputs(cx.context, producer)[0];
            if opcode == GenericOp::ShuffleVector.id()
                && cx.value_type(source) != cx.value_type(value)
            {
                break;
            }
            value = source;
        }
    }
    joined
}
