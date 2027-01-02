//! x86's operation actions for vector legalization (`X86VectorLegalization.operation_action()`
//! and `_unroll()` in Python's `x86/isel/vector_legalize.py`), for XMM pieces.
use super::features::{
    FeatureAVX2, FeatureAVX512, FeatureBWI, FeatureFMA, FeatureGFNI, FeatureSSE41, FeatureSSE42,
    FeatureSSSE3, FeatureVLX, Features,
};
use super::integer_minmax::{
    expands_abs, expands_minmax, has_abs_opcode, has_minmax_opcode, packed_minmax,
};
use super::vector_masks::compare_width;
use super::vector_policy::{TypeAction, X86VectorPolicy, element_bits, lane_only, legal_bits};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_components::is_constant_operation;
use crate::isel::vector_cuts::GraphCuts;
use crate::isel::vector_legalize::{OperationAction, VectorPolicy, lane_intrinsic};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

pub struct X86VectorLegalization {
    pub features: Features,
    pub policy: X86VectorPolicy,
    /// Whether a graph may take ZMM pieces (`zmm_registers()` of the function's policy).
    pub allow_zmm: bool,
    /// Whether a gather whose vector feeds only scalar lane stores keeps narrower pieces (Zen).
    pub split_gather_lane_stores: bool,
    /// With ZMM pieces, operations without a ZMM form work on chunks.
    pub narrow_zmm: bool,
    /// Where `cut_misfits()` (`x86/vector_cuts.rs`) took graphs apart.
    pub cuts: GraphCuts,
}

impl X86VectorLegalization {
    /// The legalization with the pieces of `policy`, which no graph widens.
    pub fn new(features: &Features, policy: X86VectorPolicy) -> Self {
        Self {
            features: features.clone(),
            policy,
            allow_zmm: false,
            split_gather_lane_stores: false,
            narrow_zmm: false,
            cuts: GraphCuts::default(),
        }
    }
}

fn vector(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector { count, element, .. } => Some((*count, element)),
        _ => None,
    }
}

fn call_return(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<LlvmType> {
    let view = matchers::call_view(cx.context, operation)?;
    let Type::Llvm(text) = view.function_type else {
        return None;
    };
    match LlvmType::from_mir_text(text) {
        LlvmType::Function { result, .. } => Some(*result),
        _ => None,
    }
}

fn int_vector(ty: &LlvmType) -> Option<(u64, u32)> {
    let (count, element) = vector(ty)?;
    match element {
        LlvmType::Integer(bits) => Some((count, *bits)),
        _ => None,
    }
}

const SATURATING: [&str; 4] = ["uadd", "usub", "sadd", "ssub"];

/// `uadd`, `usub`, `sadd` or `ssub` for a call of the saturating intrinsic of that kind on
/// integer vectors.
pub fn saturating_kind(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
) -> Option<&'static str> {
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id()
        || cx.context.operation(operation).results().is_empty()
    {
        return None;
    }
    let (count, bits) = int_vector(&call_return(cx, operation)?)?;
    let name = cx.callee_name(operation)?;
    let kind = name
        .strip_prefix("llvm.")
        .unwrap_or("")
        .split('.')
        .next()
        .unwrap_or("");
    let kind = SATURATING.iter().find(|k| **k == kind)?;
    (name == format!("llvm.{kind}.sat.v{count}i{bits}")).then_some(*kind)
}

pub(super) fn saturation_opcode(kind: &str, width: u32) -> bool {
    [8, 16].contains(&width) && ["sadd.sat", "uadd.sat", "ssub.sat", "usub.sat"].contains(&kind)
}

fn expands_saturation(kind: &str, width: u32, features: &Features) -> bool {
    ["sadd.sat", "uadd.sat", "ssub.sat", "usub.sat"].contains(&kind)
        && !saturation_opcode(kind, width)
        && (width == 32 || (width == 64 && features.contains(FeatureSSE42)))
}

/// The integer every lane of a constant vector holds (not `zeroinitializer`), if all are defined.
fn constant_lanes(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<Vec<BigInt>> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant])
        || matchers::is_zeroinitializer(cx.context, value)
    {
        return None;
    }
    let LlvmType::Vector { count, .. } = cx.value_type(value) else {
        return None;
    };
    (0..count as usize)
        .map(|lane| {
            matchers::vector_constant_lane(cx.context, value, lane)?
                .1
                .parse::<BigInt>()
                .ok()
        })
        .collect()
}

fn splat_count(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<BigInt> {
    if matchers::is_zeroinitializer(cx.context, value) {
        return Some(BigInt::from(0));
    }
    let lanes = constant_lanes(cx, value)?;
    lanes
        .iter()
        .all(|l| *l == lanes[0])
        .then(|| lanes[0].clone())
}

/// One inserted scalar in every defined shuffle lane, with a bounded walk of insert/shuffle links.
fn scalar_lane(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    lane: usize,
    depth: u32,
) -> Option<ValueId> {
    if depth == 0 {
        return None;
    }
    if matchers::matches(cx.context, value, &[GenericOp::InsertElement]) {
        let index = matchers::int_constant(cx.context, cx.input(value, 2))?;
        if *index == BigInt::from(lane) {
            return Some(cx.input(value, 1));
        }
        return scalar_lane(cx, cx.input(value, 0), lane, depth - 1);
    }
    if !matchers::matches(cx.context, value, &[GenericOp::ShuffleVector]) {
        return None;
    }
    let mask = matchers::vector_mask(cx.context, value)?;
    let mut index = (*mask.get(lane)?)?;
    let mut source = cx.input(value, 0);
    let LlvmType::Vector { count, .. } = cx.value_type(source) else {
        return None;
    };
    if index >= count as usize {
        source = cx.input(value, 1);
        index -= count as usize;
    }
    scalar_lane(cx, source, index, depth - 1)
}

pub fn scalar_splat(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<ValueId> {
    if !matchers::matches(cx.context, value, &[GenericOp::ShuffleVector]) {
        return None;
    }
    let mask = matchers::vector_mask(cx.context, value)?;
    let mut result: Option<ValueId> = None;
    for (lane, source_lane) in mask.iter().enumerate() {
        if source_lane.is_none() {
            continue;
        }
        let scalar = scalar_lane(cx, value, lane, 16)?;
        if result.is_some_and(|r| r != scalar) {
            return None;
        }
        result = Some(scalar);
    }
    result
}

fn uniform_shift(name: GenericOp, width: u32, features: &Features, zmm: bool) -> bool {
    if name == GenericOp::Ashr
        && width == 64
        && features.contains(FeatureAVX512)
        && (zmm || features.contains(FeatureVLX))
    {
        return true;
    }
    matches!(
        (name, width),
        (GenericOp::Shl | GenericOp::Lshr, 16 | 32 | 64) | (GenericOp::Ashr, 16 | 32)
    )
}

fn variable_shift(name: GenericOp, width: u32, features: &Features, zmm: bool) -> bool {
    if features.contains(FeatureAVX2)
        && matches!(
            (name, width),
            (GenericOp::Shl | GenericOp::Lshr, 32 | 64) | (GenericOp::Ashr, 32)
        )
    {
        return true;
    }
    if !features.contains(FeatureAVX512) || (!zmm && !features.contains(FeatureVLX)) {
        return false;
    }
    if name == GenericOp::Ashr && width == 64 {
        return true;
    }
    width == 16 && features.contains(FeatureBWI)
}

/// How a vector `llvm.fshl`/`llvm.fshr` is selected: a rotate of dword or qword lanes with
/// AVX-512F and VL, or a constant count the same in all lanes of word, dword or qword lanes.
fn funnel_shift_form(
    cx: &RewriteContext<'_, ()>,
    ty: &LlvmType,
    first: ValueId,
    second: ValueId,
    count: ValueId,
    features: &Features,
) -> bool {
    let Some((_, width)) = int_vector(ty) else {
        return false;
    };
    let amount = splat_count(cx, count);
    if first == second
        && [32, 64].contains(&width)
        && features.contains(FeatureAVX512)
        && features.contains(FeatureVLX)
    {
        return true;
    }
    amount.is_some() && [16, 32, 64].contains(&width)
}

const ROUNDINGS: [&str; 6] = ["roundeven", "floor", "ceil", "trunc", "rint", "nearbyint"];

/// Whether vector selection has a packed form of element-wise intrinsic `name`.
pub(super) fn native_intrinsic(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    name: &str,
    features: &Features,
) -> bool {
    let ty = call_return(cx, operation);
    let kind = name
        .strip_prefix("llvm.")
        .unwrap_or(name)
        .split('.')
        .next()
        .unwrap_or("");
    if let Some(t) = &ty
        && matches!(t, LlvmType::Vector { .. })
        && (kind == "fshl" || kind == "fshr")
    {
        let args = cx.call_arguments(operation);
        return funnel_shift_form(cx, t, args[0], args[1], args[2], features);
    }
    if let Some((_, bits)) = ty.as_ref().and_then(int_vector) {
        if name.starts_with("llvm.abs.") {
            return has_abs_opcode(bits, features);
        }
        if [8, 16, 32, 64].contains(&bits) && name.starts_with("llvm.bitreverse.") {
            return features.contains(FeatureGFNI) || features.contains(FeatureSSSE3);
        }
        if [8, 16, 32, 64].contains(&bits) && ["ctpop", "ctlz", "cttz"].contains(&kind) {
            return true;
        }
        let stem = name
            .strip_prefix("llvm.")
            .unwrap_or(name)
            .rsplit_once('.')
            .map_or("", |(s, _)| s);
        if saturation_opcode(stem, bits) {
            return true;
        }
        return super::integer_minmax::folded_saturation_only(cx, operation, 0)
            || has_minmax_opcode(kind, bits, features);
    }
    matches!(ty.as_ref().and_then(vector), Some((_, e)) if matches!(e, LlvmType::Float | LlvmType::Double))
        && (["sqrt", "fabs", "fmuladd", "arithmetic"].contains(&kind)
            || (kind == "fma" && features.contains(FeatureFMA))
            || (ROUNDINGS.contains(&kind) && features.contains(FeatureSSE41)))
}

/// The lane width of the mask a packed compare makes, when only `sext` to that width reads it.
pub(super) fn mask_compare(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    features: &Features,
) -> bool {
    if ![GenericOp::Icmp, GenericOp::Fcmp]
        .iter()
        .any(|o| o.id() == cx.context.opcode(operation))
    {
        return false;
    }
    let Some(width) = compare_width(cx, features, operation) else {
        return false;
    };
    let result = cx.result(operation);
    let uses = cx.context.value(result).uses();
    !uses.is_empty()
        && uses.iter().all(|&u| match cx.context.operand(u).owner {
            crate::ir::OperandOwner::Operation(user) => {
                cx.context.opcode(user) == GenericOp::Sext.id()
                    && matches!(cx.value_type(cx.result(user)), ty @ LlvmType::Vector { .. } if element_bits(&ty) == width)
            }
            _ => false,
        })
}

pub(super) fn splat_divisor(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<BigInt> {
    let divisor = matchers::data_inputs(cx.context, operation)[1];
    let lanes = constant_lanes(cx, divisor)?;
    (lanes.iter().all(|l| *l == lanes[0]) && lanes[0] != BigInt::from(0)).then(|| lanes[0].clone())
}

fn cheap_insert(ty: &LlvmType, features: &Features) -> bool {
    let bits = element_bits(ty);
    bits == 16 || bits == 64 || features.contains(FeatureSSE41)
}

pub(super) const PACKED_LANEWISE: [GenericOp; 27] = [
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
    GenericOp::Trunc,
    GenericOp::Zext,
    GenericOp::Sext,
    GenericOp::Fptrunc,
    GenericOp::Fpext,
    GenericOp::Fptosi,
    GenericOp::Fptoui,
    GenericOp::Sitofp,
    GenericOp::Uitofp,
    GenericOp::Ptrtoint,
    GenericOp::Inttoptr,
    GenericOp::Bitcast,
];
pub(super) const DIVISIONS: [GenericOp; 4] = [
    GenericOp::Udiv,
    GenericOp::Sdiv,
    GenericOp::Urem,
    GenericOp::Srem,
];

impl X86VectorLegalization {
    fn shuffle_reduction(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
            return false;
        }
        let name = cx.callee_name(operation).unwrap_or_default();
        if !name.starts_with("llvm.vector.reduce.") {
            return false;
        }
        let arguments = cx.call_arguments(operation);
        if arguments.len() != 1 {
            return false;
        }
        let Some((lanes, bits)) = int_vector(&cx.value_type(arguments[0])) else {
            return false;
        };
        let kind = name.split('.').nth(3).unwrap_or("");
        ((kind == "mul" && (bits == 16 || (bits == 32 && self.features.contains(FeatureSSE41))))
            || packed_minmax(kind, bits, &self.features))
            && lanes > 1
            && lanes & (lanes - 1) == 0
    }

    fn expanded_minmax(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
            return false;
        }
        let Some((lanes, bits)) = call_return(cx, operation).as_ref().and_then(int_vector) else {
            return false;
        };
        let name = cx.callee_name(operation).unwrap_or_default();
        let kind = name
            .strip_prefix("llvm.")
            .unwrap_or("")
            .split('.')
            .next()
            .unwrap_or("")
            .to_string();
        name == format!("llvm.{kind}.v{lanes}i{bits}")
            && u64::from(bits) * lanes >= 32
            && expands_minmax(&kind, bits, &self.features)
            && !super::integer_minmax::folded_saturation_only(cx, operation, 0)
    }

    pub(super) fn expanded_saturation(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
    ) -> bool {
        let Some(kind) = saturating_kind(cx, operation) else {
            return false;
        };
        let Some((lanes, bits)) = call_return(cx, operation).as_ref().and_then(int_vector) else {
            return false;
        };
        u64::from(bits) * lanes >= 32
            && expands_saturation(&format!("{kind}.sat"), bits, &self.features)
    }

    fn expanded_abs(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
            return false;
        }
        let Some((lanes, bits)) = call_return(cx, operation).as_ref().and_then(int_vector) else {
            return false;
        };
        cx.callee_name(operation).unwrap_or_default() == format!("llvm.abs.v{lanes}i{bits}")
            && expands_abs(bits, &self.features)
    }

    /// Whether `operation` goes lane by lane.
    fn unroll(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> bool {
        let opcode = cx.context.opcode(operation);
        let Some(name) = GenericOp::from_id(opcode) else {
            return false;
        };
        if is_constant_operation(opcode) || matches!(name, GenericOp::Gather | GenericOp::Scatter) {
            // Their indexed memory forms cover the chunks of legal pieces.
            return false;
        }
        // A compare whose mask its sign extensions read, and those extensions: one packed compare.
        let mask = mask_compare(cx, operation, &self.features)
            || (name == GenericOp::Sext
                && matchers::defining_op(
                    cx.context,
                    matchers::data_inputs(cx.context, operation)[0],
                )
                .is_some_and(|source| mask_compare(cx, source, &self.features)));
        let mut inputs = matchers::data_inputs(cx.context, operation);
        if name == GenericOp::ShuffleVector {
            inputs.truncate(2);
        }
        let mut vectors: Vec<LlvmType> = Vec::new();
        let values: Vec<ValueId> = cx
            .context
            .operation(operation)
            .results()
            .iter()
            .copied()
            .chain(inputs.iter().copied())
            .collect();
        for value in values {
            if cx.context.value(value).ty == Type::State {
                continue;
            }
            let shape = cx.value_type(value);
            let LlvmType::Vector {
                scalable, element, ..
            } = &shape
            else {
                continue;
            };
            if *scalable {
                super::vector_policy::refuse_scalable();
            }
            if **element == LlvmType::Integer(1) {
                if mask {
                    continue; // The mask has the lanes of the compare's operands.
                }
                return true;
            }
            if self.policy.type_action(&shape) == TypeAction::Scalarize {
                return true;
            }
            vectors.push(shape);
        }
        if name == GenericOp::BuiltinCall {
            let target = cx.callee_name(operation).unwrap_or_default();
            if target.starts_with("llvm.vector.reduce.") {
                // Integer add/and/or/xor reduce in one register, split vectors after combining pieces.
                let kind = target.split('.').nth(3).unwrap_or("");
                return !(["add", "and", "or", "xor"].contains(&kind)
                    && vectors
                        .first()
                        .is_some_and(|v| matches!(vector(v), Some((_, LlvmType::Integer(_))))));
            }
            if lane_intrinsic(&target).is_some()
                && !native_intrinsic(cx, operation, &target, &self.features)
            {
                return true;
            }
            if target.starts_with("llvm.x86.") {
                // Taken as it is, on legal types (Python's `_check_target_intrinsics()`): its
                // lanes need not line up, as PSADBW's quadwords of bytes do not.
                return false;
            }
        }
        let results = cx.context.operation(operation).results();
        if results.is_empty() || cx.context.value(results[0]).ty == Type::State {
            return false;
        }
        let ty = cx.value_type(results[0]);
        if !matches!(ty, LlvmType::Vector { .. }) {
            return false;
        }
        if name == GenericOp::Bitcast && matches!(cx.value_type(inputs[0]), LlvmType::Vector { .. })
        {
            // Regrouping bits preserves the register width.
            return false;
        }
        if name == GenericOp::Frem {
            return true; // Lane by lane `fmod` calls.
        }
        if !mask
            && [
                GenericOp::Icmp,
                GenericOp::Fcmp,
                GenericOp::Select,
                GenericOp::Gep,
            ]
            .contains(&name)
        {
            return true;
        }
        // Packed multiply-high sequences for one divisor in all lanes; qwords have no
        // multiply-high.
        if DIVISIONS.contains(&name) {
            let width = element_bits(&ty);
            let qword = self.policy.zmm
                && width == 64
                && super::vector_zmm::widest_bits(cx, operation) >= 512
                && super::vector_zmm::zmm_qword_divrem(name, &self.features);
            if (![8, 16, 32].contains(&width) && !qword) || splat_divisor(cx, operation).is_none() {
                return true;
            }
        }
        if name == GenericOp::InsertElement
            && u64::from(element_bits(&ty)) * lanes_of(&ty) > 128
            && !matchers::is_undef_or_poison(cx.context, inputs[0])
            && !cheap_insert(&ty, &self.features)
        {
            return true;
        }
        if PACKED_LANEWISE.contains(&name)
            || DIVISIONS.contains(&name)
            || name == GenericOp::BuiltinCall
            || mask
        {
            let lanes = self.policy.chunk_lanes(&vectors);
            // A loaded source's lanes are better loaded extended one by one.
            let extension = matches!(name, GenericOp::Zext | GenericOp::Sext)
                && !matchers::matches(cx.context, inputs[0], &[GenericOp::Load]);
            for (number, shape) in vectors.iter().enumerate() {
                let chunk = u64::from(element_bits(shape)) * lanes;
                // An extension's source chunk narrower than a register is the low lanes of a wider
                // one, extended in the register; the result comes first.
                if extension && number > 0 && chunk < 32 {
                    continue;
                }
                if !legal_bits(chunk as u32, self.policy.ymm, self.policy.zmm) {
                    return true;
                }
            }
        }
        if matches!(name, GenericOp::Sitofp | GenericOp::Uitofp) {
            let source = cx.value_type(inputs[0]);
            if !matches!(vector(&source), Some((_, LlvmType::Integer(32)))) {
                return true;
            }
        }
        if matches!(name, GenericOp::Fptosi | GenericOp::Fptoui)
            && !matches!(vector(&ty), Some((_, LlvmType::Integer(32))))
        {
            return true;
        }
        if matches!(name, GenericOp::Shl | GenericOp::Lshr | GenericOp::Ashr) {
            // Constants, independent hardware counts, or a scalar splat whose low-qword count can
            // feed the uniform packed form.
            let count_value = inputs[1];
            let bits = element_bits(&ty);
            let zmm = self.policy.zmm && u64::from(bits) * lanes_of(&ty) >= 512;
            let variable = variable_shift(name, bits, &self.features, zmm);
            let Some(counts) = constant_lanes(cx, count_value) else {
                return !(variable
                    || uniform_shift(name, bits, &self.features, zmm)
                        && scalar_splat(cx, count_value).is_some());
            };
            let distinct = counts.iter().collect::<crate::hash::HashSet<_>>().len();
            if !variable && distinct != 1 {
                let lanes = self.policy.chunk_lanes(&vectors);
                if !((bits == 16
                    && super::select::vectorshift::word_shift_multiply(name, &self.features)
                        .is_some())
                    || (bits == 64 && name != GenericOp::Ashr && lanes.min(lanes_of(&ty)) == 2))
                {
                    return true;
                }
            }
        }
        false
    }
}

fn lanes_of(ty: &LlvmType) -> u64 {
    vector(ty).map_or(1, |(c, _)| c)
}

impl VectorPolicy for X86VectorLegalization {
    fn type_action(&self, ty: &LlvmType) -> TypeAction {
        self.policy.type_action(ty)
    }

    fn pieces(&self, ty: &LlvmType) -> Vec<LlvmType> {
        self.policy.pieces(ty)
    }

    fn operation_action(
        &self,
        cx: &RewriteContext<'_, ()>,
        operation: OperationId,
    ) -> OperationAction {
        if self.shuffle_reduction(cx, operation)
            || self.expanded_minmax(cx, operation)
            || self.expanded_abs(cx, operation)
            || self.expanded_saturation(cx, operation)
        {
            return OperationAction::Expand;
        }
        let opcode = cx.context.opcode(operation);
        if (opcode == GenericOp::ExtractElement.id() || opcode == GenericOp::InsertElement.id())
            && matchers::int_constant(
                cx.context,
                *matchers::data_inputs(cx.context, operation).last().unwrap(),
            )
            .is_none()
        {
            return OperationAction::Stack;
        }
        if self.unroll(cx, operation) {
            OperationAction::Unroll
        } else {
            OperationAction::Legal
        }
    }

    fn interleave_lanes(&self, ty: &LlvmType) -> u64 {
        // `vpunpck*` of YMM and ZMM registers interleave each 128-bit part by itself.
        if [256, 512].contains(&(u64::from(element_bits(ty)) * lanes_of(ty))) {
            return u64::from(128 / element_bits(ty));
        }
        lanes_of(ty)
    }

    fn narrow_lanes(&self, cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<u64> {
        super::vector_ymm::narrow_lanes(self, cx, operation)
    }

    fn target_intrinsic(&self, name: &str) -> bool {
        name.starts_with("llvm.x86.")
    }

    /// Half the registers lanes of `element` take: 15 general purpose ones for integers, 16 XMM
    /// registers for floating-point lanes, 32 where AVX-512 gives xmm16 to xmm31.
    fn carried_lanes(&self, element: &LlvmType) -> u64 {
        let floating = matches!(
            element,
            LlvmType::Half
                | LlvmType::BFloat
                | LlvmType::Float
                | LlvmType::Double
                | LlvmType::X86Fp80
                | LlvmType::Fp128
                | LlvmType::PpcFp128
        );
        if !floating {
            return 15 / 2;
        }
        if self.features.contains(super::features::FeatureAVX512)
            && self.features.contains(super::features::FeatureVLX)
        {
            return 32 / 2;
        }
        16 / 2
    }

    fn lane_costs(&self, ty: &LlvmType) -> (u64, u64) {
        if matches!(vector(ty), Some((_, LlvmType::Integer(1)))) || lane_only(ty) {
            return (3, 2);
        }
        let bits = element_bits(ty);
        let insert = if cheap_insert(ty, &self.features) {
            1
        } else {
            3
        };
        let extract = if bits == 16 || self.features.contains(FeatureSSE41) {
            1
        } else {
            2
        };
        (insert, extract)
    }
}
