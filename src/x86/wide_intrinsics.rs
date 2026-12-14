//! Split lane-independent ZMM intrinsics into two YMM operations (Python
//! `x86/isel/wide_intrinsics.py`).
//!
//! `llvm.x86.pclmulqdq.512`, `llvm.x86.aesni.aes{enc,dec}{,last}.512` and
//! `llvm.x86.avx512.pternlog.{d,q}.512` become two `.256` calls on the halves of their operands,
//! whose results a shuffle joins: on a target without ZMM registers in vector legalization
//! (`zmm_registers()`) before legalization (`split_wide_intrinsic_rule()`), and on one with them
//! for a graph that takes narrower pieces (`narrow_target_intrinsics()` in `x86/vector_zmm.rs`),
//! which calls `split_wide_intrinsic()`.
//!
//! VPTERNLOG has no YMM form without AVX-512VL: there the ternary logic becomes the generic
//! bitwise operations of its truth table instead (`expand_ternary_logic()`), which legalization
//! splits like any other. `llvm.x86.avx512.pternlog.q.512(a, b, c, 150)` becomes `a ^ (b ^ c)`.

use std::cell::RefCell;
use std::rc::Rc;

use super::features::{
    Feature, FeatureAVX, FeatureAVX2, FeatureAVX512, FeatureVAES, FeatureVLX, FeatureVPCLMULQDQ,
    Features,
};
use super::simd_intrinsics::{SimdIntrinsic, SimdKind};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::{
    Const, ResultType, build, build_constant, build_iconst, build_poison, build_splat,
};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::matchers;
use crate::isel::rewrite::{RewriteContext, RewriteRule};
use crate::mir::generic::{BinOp, Plain};
use crate::mir::state::{optional_input_state, state_result};
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};

/// Intrinsics with N vector operands and an immediate of the given bits, or none, unchanged by
/// the split: lane bits, vector operands, immediate bits, the feature of the YMM form beside
/// AVX-512F and its spelling.
#[allow(clippy::type_complexity)] // Python's tuple
pub const WIDE_INTRINSICS: [(&str, u32, usize, Option<u32>, Feature, &str); 7] = [
    (
        "llvm.x86.pclmulqdq.512",
        64,
        2,
        Some(8),
        FeatureVPCLMULQDQ,
        "vpclmulqdq",
    ),
    (
        "llvm.x86.avx512.pternlog.d.512",
        32,
        3,
        Some(32),
        FeatureVLX,
        "avx512vl",
    ),
    (
        "llvm.x86.avx512.pternlog.q.512",
        64,
        3,
        Some(32),
        FeatureVLX,
        "avx512vl",
    ),
    (
        "llvm.x86.aesni.aesenc.512",
        64,
        2,
        None,
        FeatureVAES,
        "vaes",
    ),
    (
        "llvm.x86.aesni.aesenclast.512",
        64,
        2,
        None,
        FeatureVAES,
        "vaes",
    ),
    (
        "llvm.x86.aesni.aesdec.512",
        64,
        2,
        None,
        FeatureVAES,
        "vaes",
    ),
    (
        "llvm.x86.aesni.aesdeclast.512",
        64,
        2,
        None,
        FeatureVAES,
        "vaes",
    ),
];

/// Those that read no state: register-only, they can share a block's read state.
const PARALLEL_INTRINSICS: [&str; 3] = [
    "llvm.x86.pclmulqdq.512",
    "llvm.x86.avx512.pternlog.d.512",
    "llvm.x86.avx512.pternlog.q.512",
];

const TERNARY_LOGIC: [&str; 2] = [
    "llvm.x86.avx512.pternlog.d.512",
    "llvm.x86.avx512.pternlog.q.512",
];

#[allow(clippy::type_complexity)] // an entry of WIDE_INTRINSICS, Python's tuple
fn wide_intrinsic(
    name: &str,
) -> Option<(&'static str, u32, usize, Option<u32>, Feature, &'static str)> {
    WIDE_INTRINSICS.iter().find(|(n, ..)| *n == name).copied()
}

/// Register-only intrinsics that can share a block's read state (Python
/// `parallel_wide_intrinsics`).
pub fn parallel_wide_intrinsics(features: &Features) -> Vec<&'static str> {
    PARALLEL_INTRINSICS
        .iter()
        .copied()
        .filter(|name| {
            let feature = wide_intrinsic(name).expect("a wide intrinsic").4;
            features.contains(FeatureAVX512) && features.contains(feature)
        })
        .collect()
}

fn vector(bits: u32, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

fn shuffle(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    sources: (ValueId, ValueId),
    ty: &LlvmType,
    count: u64,
    start: u64,
) -> ValueId {
    let lanes: Vec<String> = (start..start + count).map(|i| format!("i32 {i}")).collect();
    let mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(vector(32, count), format!("<{}>", lanes.join(", "))),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        ty,
        &[sources.0, sources.1, mask],
        Plain,
    )
}

/// Whether `name` is one of `WIDE_INTRINSICS`.
pub fn is_wide_intrinsic(name: &str) -> bool {
    WIDE_INTRINSICS.iter().any(|(n, ..)| *n == name)
}

fn split_intrinsic(
    policy: &super::policy::X86Policy,
    refused: &RefCell<Option<String>>,
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
) -> bool {
    if super::vector_policy::zmm_registers(policy) {
        // Kept whole, or split by vector legalization where their graph takes narrower pieces.
        return false;
    }
    match split_wide_intrinsic(cx, &policy.features, call) {
        Ok(()) => true,
        Err(message) => {
            refused.borrow_mut().get_or_insert(message);
            false
        }
    }
}

/// Replace the 512-bit `call` of `WIDE_INTRINSICS` by two of 256 bits.
pub fn split_wide_intrinsic(
    cx: &mut RewriteContext<'_, ()>,
    features: &Features,
    call: OperationId,
) -> Result<(), String> {
    let name = cx.callee_name(call).unwrap_or_default();
    let (_, bits, arity, imm_bits, feature, spelling) =
        wide_intrinsic(&name).expect("a wide intrinsic");
    let lanes = 512 / bits as u64;
    let wide = vector(bits, lanes);
    let immediates: Vec<LlvmType> = imm_bits.map(LlvmType::Integer).into_iter().collect();
    let signature = |ty: &LlvmType| LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: std::iter::repeat_n(ty.clone(), arity)
            .chain(immediates.iter().cloned())
            .collect(),
        variadic: false,
    };
    let arguments = matchers::call_arguments(cx.context, call);
    let view = matchers::call_view(cx.context, call).expect("a call");
    let function_type = match view.function_type {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type != Some(signature(&wide))
        || arguments.len() != arity + immediates.len()
        || (!immediates.is_empty()
            && matchers::int_constant(cx.context, arguments[arguments.len() - 1]).is_none())
        || !view.bundles.is_empty()
    {
        return Err(format!("Invalid vector intrinsic: {name}"));
    }
    if TERNARY_LOGIC.contains(&name.as_str())
        && features.contains(FeatureAVX512)
        && !features.contains(FeatureVLX)
    {
        expand_ternary_logic(cx, call);
        return Ok(());
    }
    if !features.contains(FeatureAVX512) || !features.contains(feature) {
        return Err(format!(
            "{name} split lowering requires avx512f and {spelling}"
        ));
    }
    split_into_halves(
        cx,
        call,
        &format!("{}.256", name.strip_suffix(".512").unwrap_or(&name)),
        arity,
        &immediates,
        false,
        None,
        None,
    )?;
    Ok(())
}

/// Each half has independent lane semantics, including PSHUFB's byte indices.
const LANE_LOCAL_YMM: [(&str, Feature, &str); 6] = [
    ("llvm.x86.avx.min.ps.256", FeatureAVX, "llvm.x86.sse.min.ps"),
    ("llvm.x86.avx.max.ps.256", FeatureAVX, "llvm.x86.sse.max.ps"),
    (
        "llvm.x86.avx.min.pd.256",
        FeatureAVX,
        "llvm.x86.sse2.min.pd",
    ),
    (
        "llvm.x86.avx.max.pd.256",
        FeatureAVX,
        "llvm.x86.sse2.max.pd",
    ),
    (
        "llvm.x86.avx2.pshuf.b",
        FeatureAVX2,
        "llvm.x86.ssse3.pshuf.b.128",
    ),
    (
        "llvm.x86.avx2.pmul.hr.sw",
        FeatureAVX2,
        "llvm.x86.ssse3.pmul.hr.sw.128",
    ),
];

/// Use 128-bit forms when a connected vector graph cannot keep YMM pieces.
pub fn split_lane_local_ymm(
    cx: &mut RewriteContext<'_, ()>,
    features: &Features,
    call: OperationId,
) -> Result<bool, String> {
    let name = cx.callee_name(call).unwrap_or_default();
    let Some(&(_, feature, narrow)) = LANE_LOCAL_YMM.iter().find(|(n, ..)| *n == name) else {
        return Ok(false);
    };
    if !features.contains(feature) {
        return Ok(false);
    }
    let view = matchers::call_view(cx.context, call).expect("a call");
    let function_type = match view.function_type {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    let bundles = !view.bundles.is_empty();
    let invalid = || format!("Invalid vector intrinsic: {name}");
    let Some(LlvmType::Function { result, .. }) = &function_type else {
        return Err(invalid());
    };
    let wide = (**result).clone();
    let LlvmType::Vector {
        count: lanes,
        scalable: false,
        ..
    } = &wide
    else {
        return Err(invalid());
    };
    let signature = |ty: &LlvmType| LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: vec![ty.clone(), ty.clone()],
        variadic: false,
    };
    if lanes % 2 != 0
        || function_type.as_ref() != Some(&signature(&wide))
        || matchers::call_arguments(cx.context, call).len() != 2
        || bundles
    {
        return Err(invalid());
    }
    split_into_halves(cx, call, narrow, 2, &[], false, None, None)?;
    Ok(true)
}

/// Replace `call` by two of `name` on the halves of its `arity` vector operands, its
/// `immediates` unchanged or, with `drop_rest`, left out, and join their results.
#[allow(clippy::too_many_arguments)] // Python's `_split_into_halves`.
fn split_into_halves(
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
    name: &str,
    arity: usize,
    immediates: &[LlvmType],
    drop_rest: bool,
    rest: Option<&[ValueId]>,
    vector_form: Option<&[LlvmType]>,
) -> Result<(OperationId, OperationId), String> {
    let arguments = matchers::call_arguments(cx.context, call);
    let vectors = &arguments[..arity];
    let selector = match rest {
        Some(rest) => rest,
        None if drop_rest => &[][..],
        None => &arguments[arity..],
    };
    let block = cx.block_of(call);
    let mut state = optional_input_state(cx.context, call);
    let wide = match &matchers::call_view(cx.context, call)
        .expect("a call")
        .function_type
    {
        Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Function { result, .. } => *result,
            _ => unreachable!("a function type"),
        },
        _ => unreachable!("an LLVM function type"),
    };
    let half = half_of(&wide)?;
    let halves_of = vectors
        .iter()
        .map(|&vector| half_of(&matchers::value_type(cx.context, vector)))
        .collect::<Result<Vec<_>, _>>()?;
    let form = vector_form.unwrap_or(&halves_of);
    let signature = LlvmType::Function {
        result: Box::new(half.clone()),
        parameters: form.iter().chain(immediates).cloned().collect(),
        variadic: false,
    };
    let mut properties = matchers::generic(cx.context, call).clone();
    if let GenericProps::BuiltinCall(record) = &mut properties {
        record.callee_name = name.to_string().into();
        record.function_type = Type::Llvm(signature.mir_text());
        record.num_arguments = (vectors.len() + selector.len()) as i64;
    }

    let mut calls = Vec::new();
    for upper in [false, true] {
        let mut operands = Vec::new();
        for (&vector, piece) in vectors.iter().zip(&halves_of) {
            let vector_type = matchers::value_type(cx.context, vector);
            let poison = build_poison(cx.context, cx.function, &vector_type);
            let count = lanes_of(piece);
            let start = if upper { count } else { 0 };
            operands.push(shuffle(cx, block, (vector, poison), piece, count, start));
        }
        // VCVTPH2PS's 128-bit form reads only the low half of its register operand, but the
        // intrinsic takes eight input lanes.
        for (operand, ty) in operands.iter_mut().zip(form) {
            if *ty != matchers::value_type(cx.context, *operand) {
                *operand = pad_half(cx, block, *operand, ty)?;
            }
        }
        operands.extend_from_slice(selector);
        if let Some(input) = state {
            operands.push(input);
        }
        let piece = build(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            &operands,
            properties.clone(),
        );
        cx.context.add_result(piece, (&half).result_type());
        if state.is_some() {
            state = Some(cx.context.add_result(piece, Type::State));
        }
        calls.push(piece);
    }
    let (low, high) = (
        matchers::result_value(cx.context, calls[0]),
        matchers::result_value(cx.context, calls[1]),
    );
    let combined = shuffle(cx, block, (low, high), &wide, lanes_of(&wide), 0);
    if let Some(state) = state {
        let old = state_result(cx.context, call);
        cx.context.replace_uses_with(old, Some(state));
    }
    replace_pure(cx.context, call, combined);
    Ok((calls[0], calls[1]))
}

/// `piece`, half of a vector of type `ty`, with poison above it.
fn pad_half(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    piece: ValueId,
    ty: &LlvmType,
) -> Result<ValueId, String> {
    let half = half_of(ty)?;
    assert_eq!(half, matchers::value_type(cx.context, piece));
    let poison = build_poison(cx.context, cx.function, &half);
    Ok(shuffle(cx, block, (piece, poison), ty, lanes_of(ty), 0))
}

fn lanes_of(ty: &LlvmType) -> u64 {
    match ty {
        LlvmType::Vector { count, .. } => *count,
        _ => unreachable!("a vector type"),
    }
}

fn half_of(ty: &LlvmType) -> Result<LlvmType, String> {
    match ty {
        LlvmType::Vector {
            count,
            scalable,
            element,
        } if count % 2 == 0 => Ok(LlvmType::Vector {
            count: count / 2,
            scalable: *scalable,
            element: element.clone(),
        }),
        _ => Err(format!("Cannot split a vector of {}", ty.mir_text())),
    }
}

/// Whether `split_wide_intrinsic()` makes `name` of `WIDE_INTRINSICS` generic operations, which take
/// pieces of any width.
pub fn splits_to_generic(name: &str, features: &Features) -> bool {
    TERNARY_LOGIC.contains(&name) && !features.contains(FeatureVLX)
}

/// The bits of the narrowest form that `split_simd_intrinsic()` and `split_lane_local_ymm()` can
/// give `call` of the `intrinsic` named `name` with `features`.
pub fn narrowest_simd_form(
    context: &crate::mir::Context,
    call: OperationId,
    name: &str,
    intrinsic: &SimdIntrinsic,
    features: &Features,
) -> u32 {
    if intrinsic.bits == 256 && !LANE_LOCAL_YMM.iter().any(|(n, ..)| *n == name) {
        return 256;
    }
    if intrinsic.bits > 256
        && intrinsic
            .arguments
            .iter()
            .any(|argument| !matches!(argument, LlvmType::Vector { .. }))
        && intrinsic.kind != SimdKind::BinaryImmediate
        && !(intrinsic.kind == SimdKind::Convert
            && intrinsic.arguments.len() >= 3
            && super::masked_conversions::canonical_conversion(context, call))
    {
        return intrinsic.bits;
    }
    let mut intrinsic = intrinsic;
    while let Some(narrower) = intrinsic.narrower.as_deref() {
        let narrower = super::simd_intrinsics::simd_intrinsic(narrower).expect("the narrower form");
        if !narrower.supported(features) {
            break;
        }
        intrinsic = narrower;
    }
    intrinsic.bits
}

/// Split a 512-bit intrinsic of `simd_intrinsic()` that works within 128-bit lanes into its
/// `narrower` form on the halves of its operands, and those again while they are wider than
/// `widest` i32 lanes, the widest pieces of the call's graph. False for any other call.
pub fn split_simd_intrinsic(
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
    widest: u32,
) -> Result<bool, String> {
    let name = cx.callee_name(call).unwrap_or_default();
    match super::simd_intrinsics::simd_intrinsic(&name) {
        Some(intrinsic) if intrinsic.bits == 512 => {}
        _ => return Ok(false),
    }
    split_simd(cx, call, widest)?;
    Ok(true)
}

fn split_simd(
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
    widest: u32,
) -> Result<(), String> {
    let name = cx.callee_name(call).unwrap_or_default();
    let intrinsic = super::simd_intrinsics::simd_intrinsic(&name).expect("a SIMD intrinsic");
    if intrinsic.bits <= widest * 32 {
        return Ok(());
    }
    let view = matchers::call_view(cx.context, call).expect("a call");
    let function_type = match view.function_type {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    let expected = LlvmType::Function {
        result: Box::new(intrinsic.result.clone()),
        parameters: intrinsic.arguments.clone(),
        variadic: false,
    };
    let Some(narrower) = intrinsic.narrower.as_deref() else {
        return Err(format!("Cannot split {name}"));
    };
    if function_type != Some(expected) {
        return Err(format!("Cannot split {name}"));
    }
    // A masked AVX-512 conversion is split in its canonical form (`x86/masked_conversions.rs`):
    // its narrower form takes the source, or the source, a pass-through and a mask, which is all
    // ones again; the rounding drops out.
    let narrower_arguments = &super::simd_intrinsics::simd_intrinsic(narrower)
        .expect("the narrower form")
        .arguments;
    let is_vector = |ty: &LlvmType| matches!(ty, LlvmType::Vector { .. });
    let mut arity = narrower_arguments.len();
    let mut immediates: Vec<LlvmType> = Vec::new();
    let mut rest = None;
    if intrinsic.kind == SimdKind::BinaryImmediate {
        // Each lane by the same immediate, the last argument.
        arity -= 1;
        immediates = vec![narrower_arguments[arity].clone()];
    } else if intrinsic
        .arguments
        .iter()
        .any(|argument| !is_vector(argument))
    {
        if !super::masked_conversions::canonical_conversion(cx.context, call) {
            return Err(format!("Cannot split {name}"));
        }
        arity = narrower_arguments.iter().filter(|a| is_vector(a)).count();
        immediates = narrower_arguments[arity..]
            .iter()
            .filter(|argument| matches!(argument, LlvmType::Integer(_)))
            .cloned()
            .collect();
        if immediates.len() != narrower_arguments.len() - arity {
            return Err(format!("Cannot split {name}"));
        }
        rest = Some(
            immediates
                .iter()
                .map(|ty| build_iconst(cx.context, cx.function, ty.clone(), -1))
                .collect::<Vec<_>>(),
        );
    }
    let (first, second) = split_into_halves(
        cx,
        call,
        narrower,
        arity,
        &immediates,
        false,
        rest.as_deref(),
        Some(&narrower_arguments[..arity]),
    )?;
    split_simd(cx, first, widest)?;
    split_simd(cx, second, widest)
}

/// A term of a truth table: a built value or a constant of all zero or all one bits (Python's
/// `_ZERO` and `_ONES`), before it is built.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Term<T> {
    Zero,
    Ones,
    Value(T),
}

/// Makes the and, or or xor (`GenericOp::{And, Or, Xor}`) of two terms (Python's
/// `BitwiseBuilder`).
pub trait BitwiseBuilder<T> {
    fn binary(&mut self, op: GenericOp, a: Term<T>, b: Term<T>) -> T;
}

fn xor<T: Copy + PartialEq>(
    builder: &mut impl BitwiseBuilder<T>,
    a: Term<T>,
    b: Term<T>,
) -> Term<T> {
    match (a, b) {
        (Term::Zero, Term::Zero) | (Term::Ones, Term::Ones) => Term::Zero,
        (Term::Zero, Term::Ones) | (Term::Ones, Term::Zero) => Term::Ones,
        (a, Term::Zero) => a,
        (Term::Zero, b) => b,
        (a, b) => Term::Value(builder.binary(GenericOp::Xor, a, b)),
    }
}

fn and<T: Copy + PartialEq>(
    builder: &mut impl BitwiseBuilder<T>,
    a: Term<T>,
    b: Term<T>,
) -> Term<T> {
    match (a, b) {
        (Term::Zero, _) | (_, Term::Zero) => Term::Zero,
        (a, Term::Ones) => a,
        (Term::Ones, b) => b,
        (a, b) => Term::Value(builder.binary(GenericOp::And, a, b)),
    }
}

fn or<T: Copy + PartialEq>(
    builder: &mut impl BitwiseBuilder<T>,
    a: Term<T>,
    b: Term<T>,
) -> Term<T> {
    match (a, b) {
        (Term::Ones, _) | (_, Term::Ones) => Term::Ones,
        (a, Term::Zero) => a,
        (Term::Zero, b) => b,
        (a, b) => Term::Value(builder.binary(GenericOp::Or, a, b)),
    }
}

/// The function of `variables` whose bit `i` of `table` is its value where the variables are
/// the bits of `i`, the first the highest: a Shannon expansion on the first variable, with the
/// cofactors that are equal, complementary or constant as their cheaper forms.
pub fn truth_table<T: Copy + PartialEq>(
    builder: &mut impl BitwiseBuilder<T>,
    variables: &[T],
    table: u64,
) -> Term<T> {
    let size = 1u32 << variables.len();
    let full = if size == 64 {
        u64::MAX
    } else {
        (1u64 << size) - 1
    };
    let table = table & full;
    if table == 0 {
        return Term::Zero;
    }
    if table == full {
        return Term::Ones;
    }
    let half = size >> 1;
    let mask = (1u64 << half) - 1;
    let high = table >> half;
    let low = table & mask;
    let first = Term::Value(variables[0]);
    let others = &variables[1..];
    if high == low {
        return truth_table(builder, others, low);
    }
    if high == low ^ mask {
        let rest = truth_table(builder, others, low);
        return xor(builder, first, rest);
    }
    if low == 0 {
        let rest = truth_table(builder, others, high);
        return and(builder, first, rest);
    }
    if high == 0 {
        let inverse = xor(builder, first, Term::Ones);
        let rest = truth_table(builder, others, low);
        return and(builder, inverse, rest);
    }
    if high == mask {
        let rest = truth_table(builder, others, low);
        return or(builder, first, rest);
    }
    if low == mask {
        let inverse = xor(builder, first, Term::Ones);
        let rest = truth_table(builder, others, high);
        return or(builder, inverse, rest);
    }
    // low ^ (first & (high ^ low)): where `first` is set, the low half turns into the high one.
    let low_term = truth_table(builder, others, low);
    let change = truth_table(builder, others, high ^ low);
    let switched = and(builder, first, change);
    xor(builder, low_term, switched)
}

/// Builds the operations of `truth_table()` in front of `call` (Python's `_VectorBuilder`).
struct VectorBuilder<'a, 'b> {
    cx: &'a mut RewriteContext<'b, ()>,
    block: BlockId,
    ty: LlvmType,
    /// The constants built so far: all zero and all one bits.
    built: [Option<ValueId>; 2],
}

impl VectorBuilder<'_, '_> {
    fn value(&mut self, term: Term<ValueId>) -> ValueId {
        let (slot, constant) = match term {
            Term::Value(value) => return value,
            Term::Zero => (0, 0),
            Term::Ones => (1, -1),
        };
        if let Some(value) = self.built[slot] {
            return value;
        }
        let value = build_splat(self.cx.context, self.cx.function, &self.ty, constant);
        self.built[slot] = Some(value);
        value
    }
}

impl BitwiseBuilder<ValueId> for VectorBuilder<'_, '_> {
    fn binary(&mut self, op: GenericOp, a: Term<ValueId>, b: Term<ValueId>) -> ValueId {
        let operands = [self.value(a), self.value(b)];
        let ty = self.ty.clone();
        self.cx
            .build_value(self.block, op, &ty, &operands, BinOp::new())
    }
}

/// Replace `llvm.x86.avx512.pternlog.{d,q}.512(a, b, c, imm)` by the and, or and xor of `a`, `b`
/// and `c` its table `imm` describes: bit `4a + 2b + c` of `imm` is the result bit (VPTERNLOG).
pub fn expand_ternary_logic(cx: &mut RewriteContext<'_, ()>, call: OperationId) {
    let arguments = matchers::call_arguments(cx.context, call);
    let &[a, b, c, selector] = arguments.as_slice() else {
        panic!("four arguments of ternary logic");
    };
    let table = matchers::int_constant(cx.context, selector).expect("a constant truth table");
    let table = u64::try_from(table & num_bigint::BigInt::from(0xff)).expect("a byte");
    let ty = cx.value_type(cx.result(call));
    assert!(matches!(ty, LlvmType::Vector { .. }));
    let block = cx.block_of(call);
    let mut builder = VectorBuilder {
        cx,
        block,
        ty,
        built: [None; 2],
    };
    let term = truth_table(&mut builder, &[a, b, c], table);
    let value = builder.value(term);
    replace_pure(cx.context, call, value);
}

/// The rule splitting the ZMM forms (Python `split_wide_intrinsic_rule`); a refusal leaves its
/// message in `refused`.
pub fn split_wide_intrinsic_rule(
    policy: super::policy::X86Policy,
    refused: Rc<RefCell<Option<String>>>,
) -> RewriteRule<()> {
    let names: Vec<&str> = WIDE_INTRINSICS.iter().map(|(name, ..)| *name).collect();
    RewriteRule::new("split_intrinsic", move |cx, call| {
        split_intrinsic(&policy, &refused, cx, call)
    })
    .on_callees(&names)
}

#[cfg(test)]
mod tests {
    //! The bitwise operations `truth_table()` makes of every VPTERNLOG table (Python's
    //! `test/unit/test_ternary_logic.py`).
    use super::*;

    /// Eight result bits, one per row of a three-input truth table.
    #[derive(Default)]
    struct Evaluator {
        operations: usize,
    }

    fn bits(term: Term<u8>) -> u8 {
        match term {
            Term::Zero => 0,
            Term::Ones => 0xff,
            Term::Value(value) => value,
        }
    }

    impl BitwiseBuilder<u8> for Evaluator {
        fn binary(&mut self, op: GenericOp, a: Term<u8>, b: Term<u8>) -> u8 {
            self.operations += 1;
            let (x, y) = (bits(a), bits(b));
            match op {
                GenericOp::And => x & y,
                GenericOp::Or => x | y,
                GenericOp::Xor => x ^ y,
                other => panic!("{other:?}"),
            }
        }
    }

    // Row `i` of the table has a = bit 2 of `i`, b = bit 1 and c = bit 0.
    const VARIABLES: [u8; 3] = [0xf0, 0xcc, 0xaa];

    fn evaluate(table: u64) -> (u64, usize) {
        let mut evaluator = Evaluator::default();
        let result = truth_table(&mut evaluator, &VARIABLES, table);
        (u64::from(bits(result)), evaluator.operations)
    }

    #[test]
    fn every_table() {
        for table in 0..256 {
            let (bits, operations) = evaluate(table);
            assert_eq!(bits, table, "table {table:#04x} gives {bits:#04x}");
            assert!(operations <= 8, "table {table:#04x} takes {operations}");
        }
    }

    #[test]
    fn common_tables() {
        // a ^ b ^ c, the bitwise select of b and c by a, and a lone input.
        assert_eq!(evaluate(0x96), (0x96, 2));
        assert_eq!(evaluate(0xca), (0xca, 3));
        assert_eq!(evaluate(0xf0), (0xf0, 0));
        assert_eq!(evaluate(0x00), (0x00, 0));
        assert_eq!(evaluate(0xff), (0xff, 0));
    }
}
