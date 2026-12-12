//! x86's conversions of `half` for `isel/half_promotion.rs`: F16C's VCVTPH2PS and VCVTPS2PH where
//! the function has them, the integer arithmetic of `isel/half_bits.rs` otherwise and for
//! `bfloat` (Python's `x86/isel/half_conversions.py`).
//!
//! With F16C a scalar converts in lane 0 of an XMM register, as LLVM does:
//!
//! ```text
//!     %f = fpext half %h to float   ->   vmovd %edi, %xmm0; vcvtph2ps %xmm0, %xmm0
//! ```
//!
//! the bits inserted into an `<8 x i16>`, converted by `llvm.x86.vcvtph2ps.128` and lane 0
//! extracted; back by `llvm.x86.vcvtps2ph.128` with rounding immediate 4, the current mode. Lanes
//! convert as they are: `<8 x half>` by `llvm.x86.vcvtph2ps.256`, `<4 x half>` widened to eight
//! lanes for the 128-bit form, `<16 x half>` by `llvm.x86.avx512.mask.vcvtph2ps.512` of all lanes
//! where the function has AVX-512 and as two halves of eight otherwise. These are how Clang's
//! `_cvtsh_ss()`, `_mm_cvtph_ps()` and `_mm256_cvtph_ps()` arrive: as `fpext` of `half`. The 128-
//! and 256-bit `vcvtph2ps` intrinsics are those LLVM had before it expressed them as `fpext`; here
//! they name the instructions for vector legalization and selection (`x86/simd_intrinsics.rs`).
use super::features::{FeatureAVX512, FeatureF16C, Features};
use crate::ir::{BlockId, ValueId};
use crate::isel::generic_build::{Const, build_constant, build_iconst, build_poison};
use crate::isel::half_bits::{from_float, to_float};
use crate::isel::half_promotion::HalfConversions;
use crate::isel::rewrite::RewriteContext;
use crate::mir::generic::Plain;
use crate::mir::{GenericOp, LlvmType};

/// The current rounding mode.
const CURRENT: i64 = 4;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

fn vector(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

fn eight_bits() -> LlvmType {
    vector(LlvmType::Integer(16), 8)
}

/// The value of a call of the intrinsic `name`, which orders against nothing.
fn call(cx: Cx, block: BlockId, name: &str, result: LlvmType, arguments: &[ValueId]) -> ValueId {
    let signature = LlvmType::Function {
        result: Box::new(result),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    let operation = cx.build_external_call(
        block,
        name,
        &signature,
        arguments,
        None,
        Some(crate::isel::call_state::unordered_attributes()),
    );
    cx.result(operation)
}

/// Lane 0 of `vector`, of type `ty`.
fn lane(cx: Cx, block: BlockId, vector: ValueId, ty: LlvmType) -> ValueId {
    let zero = build_iconst(cx.context, cx.function, LlvmType::Integer(64), 0);
    cx.build_value(block, GenericOp::ExtractElement, ty, &[vector, zero], Plain)
}

/// `value` in lane 0 of a vector of `ty`, the other lanes poison.
fn in_lane(cx: Cx, block: BlockId, ty: &LlvmType, value: ValueId) -> ValueId {
    let poison = build_poison(cx.context, cx.function, ty);
    let zero = build_iconst(cx.context, cx.function, LlvmType::Integer(64), 0);
    cx.build_value(
        block,
        GenericOp::InsertElement,
        ty,
        &[poison, value, zero],
        Plain,
    )
}

/// The constant `<N x i32>` of `indices`, a poison lane for none.
fn indices(cx: Cx, indices: &[Option<u64>]) -> ValueId {
    let text: Vec<String> = indices
        .iter()
        .map(|index| match index {
            Some(index) => format!("i32 {index}"),
            None => "i32 poison".to_string(),
        })
        .collect();
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32), indices.len() as u64),
            format!("<{}>", text.join(", ")),
        ),
    )
}

/// `<lanes x i16>` bits in the low lanes of an `<8 x i16>`.
fn widen(cx: Cx, block: BlockId, bits: ValueId, lanes: u64) -> ValueId {
    let ty = vector(LlvmType::Integer(16), lanes);
    let order: Vec<Option<u64>> = (0..8).map(|lane| (lane < lanes).then_some(lane)).collect();
    let poison = build_poison(cx.context, cx.function, &ty);
    let mask = indices(cx, &order);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        eight_bits(),
        &[bits, poison, mask],
        Plain,
    )
}

/// The `lanes` of `first` and `second` (poison for none) together.
fn shuffle(
    cx: Cx,
    block: BlockId,
    first: ValueId,
    second: Option<ValueId>,
    lanes: std::ops::Range<u64>,
) -> ValueId {
    let ty = cx.value_type(first);
    let LlvmType::Vector { element, .. } = &ty else {
        unreachable!("a vector");
    };
    let element = (**element).clone();
    let second = match second {
        Some(second) => second,
        None => build_poison(cx.context, cx.function, &ty),
    };
    let order: Vec<Option<u64>> = lanes.clone().map(Some).collect();
    let mask = indices(cx, &order);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector(element, order.len() as u64),
        &[first, second, mask],
        Plain,
    )
}

fn f16c_to_float(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> ValueId {
    if *ty != LlvmType::Half {
        return to_float(cx, block, ty, bits);
    }
    let lanes = in_lane(cx, block, &eight_bits(), bits);
    let floats = call(
        cx,
        block,
        "llvm.x86.vcvtph2ps.128",
        vector(LlvmType::Float, 4),
        &[lanes],
    );
    lane(cx, block, floats, LlvmType::Float)
}

fn f16c_from_float(cx: Cx, block: BlockId, ty: &LlvmType, value: ValueId) -> ValueId {
    if *ty != LlvmType::Half {
        return from_float(cx, block, ty, value);
    }
    let lanes = in_lane(cx, block, &vector(LlvmType::Float, 4), value);
    let rounding = build_iconst(cx.context, cx.function, LlvmType::Integer(32), CURRENT);
    let bits = call(
        cx,
        block,
        "llvm.x86.vcvtps2ph.128",
        eight_bits(),
        &[lanes, rounding],
    );
    lane(cx, block, bits, LlvmType::Integer(16))
}

/// The `float` lanes of `bits`, the lanes of `ty`, with AVX-512 where `avx512` (Python's
/// `_F16CVectors`).
fn f16c_vectors(
    cx: Cx,
    block: BlockId,
    ty: &LlvmType,
    bits: ValueId,
    avx512: bool,
) -> Option<ValueId> {
    let LlvmType::Vector { count, element, .. } = ty else {
        unreachable!("a vector");
    };
    let lanes = *count;
    if **element != LlvmType::Half || ![4, 8, 16].contains(&lanes) {
        return None;
    }
    let floats = vector(LlvmType::Float, lanes);
    if lanes == 4 {
        let widened = widen(cx, block, bits, 4);
        return Some(call(
            cx,
            block,
            "llvm.x86.vcvtph2ps.128",
            floats,
            &[widened],
        ));
    }
    if lanes == 8 {
        return Some(call(cx, block, "llvm.x86.vcvtph2ps.256", floats, &[bits]));
    }
    if !avx512 {
        let mut halves = Vec::new();
        for start in [0, 8] {
            let half = shuffle(cx, block, bits, None, start..start + 8);
            halves.push(call(
                cx,
                block,
                "llvm.x86.vcvtph2ps.256",
                vector(LlvmType::Float, 8),
                &[half],
            ));
        }
        return Some(shuffle(cx, block, halves[0], Some(halves[1]), 0..16));
    }
    let poison = build_poison(cx.context, cx.function, &floats);
    let all = build_iconst(cx.context, cx.function, LlvmType::Integer(16), -1);
    let rounding = build_iconst(cx.context, cx.function, LlvmType::Integer(32), CURRENT);
    Some(call(
        cx,
        block,
        "llvm.x86.avx512.mask.vcvtph2ps.512",
        floats,
        &[bits, poison, all, rounding],
    ))
}

fn f16c_vectors_avx2(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> Option<ValueId> {
    f16c_vectors(cx, block, ty, bits, false)
}

fn f16c_vectors_avx512(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> Option<ValueId> {
    f16c_vectors(cx, block, ty, bits, true)
}

/// F16C's conversions where `features` have it, else the default.
pub fn x86_half_conversions(features: &Features) -> HalfConversions {
    if !features.contains(FeatureF16C) {
        return HalfConversions::default();
    }
    HalfConversions {
        to_float: f16c_to_float,
        from_float: f16c_from_float,
        vector_to_float: if features.contains(FeatureAVX512) {
            f16c_vectors_avx512
        } else {
            f16c_vectors_avx2
        },
    }
}
