//! x86's conversions of `half` for `isel/half_promotion.rs`: F16C's VCVTPH2PS and VCVTPS2PH where
//! the function has them, compiler-rt's `__extendhfsf2` and `__truncsfhf2` otherwise, as llc
//! calls them, and the integer arithmetic of `isel/half_bits.rs` for `bfloat`; `fptrunc` of a
//! `double` calls `__truncdfhf2` or `__truncdfbf2` (Python's `x86/isel/half_conversions.py`).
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
//! where the function has AVX-512 and as two halves of eight otherwise. Other counts up to 16
//! convert as the next of these, with undefined lanes above: a pair of scale and bias, `<2 x half>`,
//! is one `vcvtph2ps`. These are how Clang's `_cvtsh_ss()`, `_mm_cvtph_ps()` and
//! `_mm256_cvtph_ps()` arrive: as `fpext` of `half`. The 128- and 256-bit `vcvtph2ps` intrinsics are
//! those LLVM had before it expressed them as `fpext`; here they name the instructions for vector
//! legalization and selection (`x86/simd_intrinsics.rs`). The selector can fold a four-lane load
//! through the padding shuffle: that form of VCVTPH2PS reads precisely the original four words.
use super::features::{FeatureAVX512, FeatureF16C, Features};
use crate::ir::{BlockId, ValueId};
use crate::isel::generic_build::{Const, build_constant, build_iconst, build_poison};
use crate::isel::half_bits::{from_float, to_float};
use crate::isel::half_promotion::HalfConversions;
use crate::isel::rewrite::RewriteContext;
use crate::mir::generic::{Cast, Plain};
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

/// `value` in the low lanes of a vector of `lanes` lanes, the others poison.
fn padded(cx: Cx, block: BlockId, value: ValueId, lanes: u64) -> ValueId {
    let ty = cx.value_type(value);
    let LlvmType::Vector { count, element, .. } = &ty else {
        unreachable!("a vector");
    };
    if *count == lanes {
        return value;
    }
    let order: Vec<Option<u64>> = (0..lanes)
        .map(|lane| (lane < *count).then_some(lane))
        .collect();
    let poison = build_poison(cx.context, cx.function, &ty);
    let mask = indices(cx, &order);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector((**element).clone(), lanes),
        &[value, poison, mask],
        Plain,
    )
}

/// The lanes of `ty`, and the lanes, 4, 8 or 16, of the packed conversion that converts it; none
/// where its lanes go one by one.
fn packed_lanes(ty: &LlvmType) -> Option<(u64, u64)> {
    let LlvmType::Vector { count, element, .. } = ty else {
        unreachable!("a vector");
    };
    if **element != LlvmType::Half || !(2..=16).contains(count) {
        return None;
    }
    let lanes = [4, 8, 16].into_iter().find(|lanes| count <= lanes)?;
    Some((*count, lanes))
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
    let (count, lanes) = packed_lanes(ty)?;
    let bits = padded(cx, block, bits, lanes.max(8));
    let floats = f16c_packed(cx, block, lanes, bits, avx512);
    Some(if lanes == count {
        floats
    } else {
        shuffle(cx, block, floats, None, 0..count)
    })
}

/// `lanes` floats, 4, 8 or 16, of the low lanes of `bits`.
fn f16c_packed(cx: Cx, block: BlockId, lanes: u64, bits: ValueId, avx512: bool) -> ValueId {
    let floats = vector(LlvmType::Float, lanes);
    if lanes == 4 {
        return call(cx, block, "llvm.x86.vcvtph2ps.128", floats, &[bits]);
    }
    if lanes == 8 {
        return call(cx, block, "llvm.x86.vcvtph2ps.256", floats, &[bits]);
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
        return shuffle(cx, block, halves[0], Some(halves[1]), 0..16);
    }
    let poison = build_poison(cx.context, cx.function, &floats);
    let all = build_iconst(cx.context, cx.function, LlvmType::Integer(16), -1);
    let rounding = build_iconst(cx.context, cx.function, LlvmType::Integer(32), CURRENT);
    call(
        cx,
        block,
        "llvm.x86.avx512.mask.vcvtph2ps.512",
        floats,
        &[bits, poison, all, rounding],
    )
}

fn f16c_vectors_avx2(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> Option<ValueId> {
    f16c_vectors(cx, block, ty, bits, false)
}

fn f16c_vectors_avx512(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> Option<ValueId> {
    f16c_vectors(cx, block, ty, bits, true)
}

/// VCVTPS2PH of 4, 8 or 16 `float` lanes, 16 as two of eight, and of fewer lanes with undefined
/// ones above.
fn f16c_from_floats(cx: Cx, block: BlockId, ty: &LlvmType, value: ValueId) -> Option<ValueId> {
    let (count, lanes) = packed_lanes(ty)?;
    let value = padded(cx, block, value, lanes);
    let rounding = build_iconst(cx.context, cx.function, LlvmType::Integer(32), CURRENT);
    let eight = "llvm.x86.vcvtps2ph.256";
    let bits = match lanes {
        4 => {
            let name = "llvm.x86.vcvtps2ph.128";
            call(cx, block, name, eight_bits(), &[value, rounding])
        }
        8 => call(cx, block, eight, eight_bits(), &[value, rounding]),
        _ => {
            let [low, high] = [0, 8].map(|start| {
                let half = shuffle(cx, block, value, None, start..start + 8);
                call(cx, block, eight, eight_bits(), &[half, rounding])
            });
            shuffle(cx, block, low, Some(high), 0..16)
        }
    };
    Some(if lanes.max(8) == count {
        bits
    } else {
        shuffle(cx, block, bits, None, 0..count)
    })
}

/// A call of the runtime function `name`, which stands for a pure conversion: it reads the
/// arbitrary state, as `frem`'s `fmod` does.
fn runtime(cx: Cx, block: BlockId, name: &str, ty: &LlvmType, argument: ValueId) -> ValueId {
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let call = crate::isel::runtime_calls::build_runtime_call(
        cx,
        block,
        name,
        ty,
        &[argument],
        Some(state),
        true,
    );
    cx.result(call)
}

fn bits(cx: Cx, block: BlockId, value: ValueId) -> ValueId {
    cx.build_value(
        block,
        GenericOp::Bitcast,
        LlvmType::Integer(16),
        &[value],
        Cast::new(),
    )
}

/// compiler-rt's `__extendhfsf2`, as llc calls it without F16C; a `bfloat` is its bits shifted
/// into place.
fn libcall_to_float(cx: Cx, block: BlockId, ty: &LlvmType, bits: ValueId) -> ValueId {
    if *ty != LlvmType::Half {
        return to_float(cx, block, ty, bits);
    }
    let value = cx.build_value(block, GenericOp::Bitcast, ty, &[bits], Cast::new());
    runtime(cx, block, "__extendhfsf2", &LlvmType::Float, value)
}

fn libcall_from_float(cx: Cx, block: BlockId, ty: &LlvmType, value: ValueId) -> ValueId {
    if *ty != LlvmType::Half {
        return from_float(cx, block, ty, value);
    }
    let half = runtime(cx, block, "__truncsfhf2", ty, value);
    bits(cx, block, half)
}

/// `__truncdfhf2` or `__truncdfbf2`, which round once, as llc calls them with or without F16C.
fn libcall_from_double(cx: Cx, block: BlockId, ty: &LlvmType, value: ValueId) -> Option<ValueId> {
    let name = if *ty == LlvmType::Half {
        "__truncdfhf2"
    } else {
        "__truncdfbf2"
    };
    let half = runtime(cx, block, name, ty, value);
    Some(bits(cx, block, half))
}

/// F16C's conversions where `features` have it, else compiler-rt's; `fptrunc` of a `double`
/// always calls compiler-rt.
pub fn x86_half_conversions(features: &Features) -> HalfConversions {
    if !features.contains(FeatureF16C) {
        return HalfConversions {
            to_float: libcall_to_float,
            from_float: libcall_from_float,
            from_double: Some(libcall_from_double),
            ..HalfConversions::default()
        };
    }
    HalfConversions {
        to_float: f16c_to_float,
        from_float: f16c_from_float,
        from_double: Some(libcall_from_double),
        vector_to_float: if features.contains(FeatureAVX512) {
            f16c_vectors_avx512
        } else {
            f16c_vectors_avx2
        },
        vector_from_float: f16c_from_floats,
    }
}
