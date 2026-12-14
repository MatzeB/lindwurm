//! Rewrite the AVX2 gather intrinsics as `g.gather` (`isel/gather.rs`), and the AVX-512 ones as
//! `llvm.masked.gather` (Python's `x86/isel/gather_intrinsics.py`).
//!
//! `llvm.x86.avx2.gather.d.ps.256(src, base, index, mask, scale)` loads lane `i` from
//! `base + sext(index[i]) * scale` where lane `i` of `mask` has its sign bit set, and takes lane
//! `i` of `src` elsewhere: `g.gather` with an integer mask, the floating-point mask bitcast to
//! integer lanes. The name says the index lanes (`d`, `q`) and the data lanes (`d`, `q`, `ps`,
//! `pd`), and `.256` a YMM register for the wider of the two. Where the index has more lanes than
//! the data (`gather.d.q`, `gather.d.pd`), the data's number of low index lanes is gathered; where
//! the data has more (`gather.q.d`, `gather.q.ps`), as many lanes as the index has are gathered
//! from the low lanes of `src` and `mask`, and the rest of the result is zero, as the instruction
//! leaves it. Selection then takes the VGATHER of the shapes (`select/gather.rs`), as for
//! `llvm.masked.gather`.
//!
//! `llvm.x86.avx512.mask.gather.dpi.512(src, base, index, mask, scale)` has an `<N x i1>` mask,
//! as `llvm.masked.gather` does; it becomes that of the addresses
//! `getelementptr iS, ptr base, sext(index)`, S the scale in bits, which the masked memory
//! rewrite keeps for the ZMM gather and `isel/gather.rs` takes apart into base, index and scale
//! again. Its name says the index (`d`, `q`) and data lanes (`i`, `q` integers, `s`, `d`
//! floating-point) of 512 bits for the wider of the two. Those of 128 and 256 bits are
//! `gather3siv4.df` and its kin, named as the scatters are (`x86/scatter_intrinsics.rs`): their low
//! lanes are gathered as for AVX2.
use std::cell::RefCell;
use std::rc::Rc;

use super::features::{FeatureAVX2, FeatureAVX512, FeatureVLX};
use super::policy::X86Policy;
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{Const, ResultType, build_constant, build_poison, build_values};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{Cast, Gather, Plain};
use crate::mir::state::{input_state, optional_input_state, state_result};
use crate::mir::{DataValue, GenericOp, GenericProps, LlvmType, Type};

fn vector(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

fn lanes_of(ty: &LlvmType) -> (u64, LlvmType) {
    match ty {
        LlvmType::Vector { count, element, .. } => (*count, (**element).clone()),
        _ => unreachable!("a vector"),
    }
}

/// The rule (Python's `gather_intrinsic_rule`); a call it cannot take is reported in `refused`.
pub fn gather_intrinsic_rule<X: 'static>(
    policy: X86Policy,
    refused: Rc<RefCell<Option<String>>>,
) -> RewriteRule<X> {
    RewriteRule::new("gather intrinsics", move |cx, call| {
        match rewrite(&policy, cx, call) {
            Ok(changed) => changed,
            Err(message) => {
                refused.borrow_mut().get_or_insert(message);
                false
            }
        }
    })
    .on_callee_prefixes(&["llvm.x86.avx2.gather."])
}

/// The data and index types of gather intrinsic `name`.
fn signature<X>(
    cx: &RewriteContext<'_, X>,
    call: OperationId,
    name: &str,
) -> Result<(LlvmType, LlvmType), String> {
    let unknown = || format!("Unknown gather intrinsic {name}");
    let rest = name
        .strip_prefix("llvm.x86.avx2.gather.")
        .ok_or_else(unknown)?;
    let (rest, wide) = match rest.strip_suffix(".256") {
        Some(rest) => (rest, true),
        None => (rest, false),
    };
    let (index_letter, data_letter) = rest.split_once('.').ok_or_else(unknown)?;
    let element = match data_letter {
        "d" => LlvmType::Integer(32),
        "q" => LlvmType::Integer(64),
        "ps" => LlvmType::Float,
        "pd" => LlvmType::Double,
        _ => return Err(unknown()),
    };
    let index_bits: u64 = match index_letter {
        "d" => 32,
        "q" => 64,
        _ => return Err(unknown()),
    };
    let bits: u64 = if wide { 256 } else { 128 };
    let data_bits: u64 = if matches!(data_letter, "d" | "ps") {
        32
    } else {
        64
    };
    // The wider of the lanes fills the register; the other fills 128 bits.
    let lanes = bits / data_bits.max(index_bits);
    let data = vector(element, lanes.max(128 / data_bits));
    let index = vector(
        LlvmType::Integer(index_bits as u32),
        lanes.max(128 / index_bits),
    );
    let signature = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
            LlvmType::Function {
                result, variadic, ..
            } => Some((*result, variadic)),
            _ => None,
        },
        _ => None,
    };
    let arguments: Vec<LlvmType> = cx
        .call_arguments(call)
        .into_iter()
        .map(|argument| cx.value_type(argument))
        .collect();
    if signature != Some((data.clone(), false))
        || arguments
            != [
                data.clone(),
                LlvmType::Pointer { address_space: 0 },
                index.clone(),
                data.clone(),
                LlvmType::Integer(8),
            ]
    {
        return Err(format!("Invalid signature for {name}"));
    }
    Ok((data, index))
}

fn shuffle<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    first: ValueId,
    second: ValueId,
    lanes: &[u64],
) -> ValueId {
    let (_, element) = lanes_of(&cx.value_type(first));
    let text: Vec<String> = lanes.iter().map(|lane| format!("i32 {lane}")).collect();
    let indices = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32), lanes.len() as u64),
            format!("<{}>", text.join(", ")),
        ),
    );
    let block = cx.block_of(call);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector(element, lanes.len() as u64),
        &[first, second, indices],
        Plain,
    )
}

fn low_lanes<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    value: ValueId,
    lanes: u64,
) -> ValueId {
    let ty = cx.value_type(value);
    if lanes_of(&ty).0 == lanes {
        return value;
    }
    let poison = build_poison(cx.context, cx.function, &ty);
    shuffle(cx, call, value, poison, &(0..lanes).collect::<Vec<_>>())
}

/// Whether constant `mask` has the sign bit of every lane set: a vector of integer or
/// floating-point lanes as written, not a splat or `zeroinitializer`.
fn all_lanes<X>(cx: &RewriteContext<'_, X>, mask: ValueId, bits: u32) -> bool {
    let Some(op) = matchers::defining_op(cx.context, mask) else {
        return false;
    };
    if cx.context.opcode(op) != GenericOp::Constant.id() {
        return false;
    }
    let GenericProps::LlvmSource(source) = matchers::generic(cx.context, op) else {
        return false;
    };
    let Some(DataValue::String(text)) = source.attributes.get("constant") else {
        return false;
    };
    let Some((_, rest)) = text
        .to_str()
        .and_then(|text| text.strip_prefix('<'))
        .and_then(|rest| rest.split_once('>'))
    else {
        return false;
    };
    let Some(inner) = rest
        .trim()
        .strip_prefix('<')
        .and_then(|rest| rest.strip_suffix('>'))
    else {
        return false;
    };
    crate::isel::constant_expr::split_top_level(inner)
        .iter()
        .all(|lane| {
            let Some((lane_type, value)) = lane.trim().split_once(' ') else {
                return false;
            };
            let value = value.trim();
            let encoded = match lane_type {
                "float" => crate::llvm_text::floating::parse_value_literal(
                    &crate::llvm_ir::Type::Float,
                    value,
                ),
                "double" => crate::llvm_text::floating::parse_value_literal(
                    &crate::llvm_ir::Type::Double,
                    value,
                ),
                _ if lane_type == format!("i{bits}") => {
                    value.parse::<num_bigint::BigInt>().ok().and_then(|v| {
                        let mask = (num_bigint::BigInt::from(1u8) << bits) - 1u8;
                        num_traits::ToPrimitive::to_u128(&(v & mask))
                    })
                }
                _ => None,
            };
            encoded.is_some_and(|encoded| encoded >> (bits - 1) & 1 != 0)
        })
}

fn rewrite<X>(
    policy: &X86Policy,
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
) -> Result<bool, String> {
    let name = cx.callee_name(call).unwrap_or_default();
    let (data, index_type) = signature(cx, call, &name)?;
    if !policy.features.contains(FeatureAVX2) {
        return Err(format!("{name} requires the avx2 target feature"));
    }
    let arguments = cx.call_arguments(call);
    let (mut source, base, index, mask, scale_value) = (
        arguments[0],
        arguments[1],
        arguments[2],
        arguments[3],
        arguments[4],
    );
    let scale = matchers::int_constant(cx.context, scale_value)
        .and_then(num_traits::ToPrimitive::to_i64)
        .filter(|scale| [1, 2, 4, 8].contains(scale))
        .ok_or_else(|| format!("{name} needs a constant scale of 1, 2, 4 or 8"))?;
    let (data_lanes, element) = lanes_of(&data);
    let bits = if matches!(element, LlvmType::Integer(32) | LlvmType::Float) {
        32
    } else {
        64
    };
    if all_lanes(cx, mask, bits) {
        // Every lane loads: the source is not read.
        source = build_poison(cx.context, cx.function, &data);
    }
    let lanes = data_lanes.min(lanes_of(&index_type).0);
    let gathered = vector(element.clone(), lanes);
    let index = low_lanes(cx, call, index, lanes);
    let source = low_lanes(cx, call, source, lanes);
    let mut mask = low_lanes(cx, call, mask, lanes);
    let block = cx.block_of(call);
    if !matches!(element, LlvmType::Integer(_)) {
        mask = cx.build_value(
            block,
            GenericOp::Bitcast,
            vector(LlvmType::Integer(bits), lanes),
            &[mask],
            Cast::new(),
        );
    }
    let state = input_state(cx.context, call);
    let results = build_values(
        cx.context,
        block,
        GenericOp::Gather,
        [(&gathered).result_type(), Type::State],
        &[base, index, mask, source, state],
        Gather {
            align: 1,
            ..Gather::new(scale)
        },
    );
    let (mut value, state) = (results[0], results[1]);
    if lanes < data_lanes {
        // The lanes above the gathered ones are zero.
        let zeros = build_constant(
            cx.context,
            cx.function,
            &Const::Text(gathered.clone(), "zeroinitializer".into()),
        );
        value = shuffle(cx, call, value, zeros, &(0..data_lanes).collect::<Vec<_>>());
    }
    let old = cx.result(call);
    cx.context.replace_uses_with(old, Some(value));
    let old_state = state_result(cx.context, call);
    cx.context.replace_uses_with(old_state, Some(state));
    cx.context.invalidate_operation(call);
    Ok(true)
}

/// The rule of the AVX-512 gathers (Python's `avx512_gather_intrinsic_rule`).
pub fn avx512_gather_intrinsic_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("AVX-512 gather intrinsics", move |cx, call| {
        rewrite_wide(&policy, cx, call)
    })
    .on_callee_prefixes(&["llvm.x86.avx512.mask.gather"])
}

/// The index bits, the data letter and the bits of the register of `name`,
/// `llvm\.x86\.avx512\.mask\.gather\.([dq])p([idsq])\.512` or
/// `llvm\.x86\.avx512\.mask\.gather3(siv|div)([248])\.(df|di|sf|si)`.
fn wide_name(name: &str) -> Option<(u64, char, u64)> {
    let rest = name.strip_prefix("llvm.x86.avx512.mask.gather")?;
    if let Some(rest) = rest.strip_prefix('3') {
        let (index_bits, rest) = match rest.strip_prefix("siv") {
            Some(rest) => (32, rest),
            None => (64, rest.strip_prefix("div")?),
        };
        let (count, letters) = rest.split_once('.')?;
        let count: u64 = match count {
            "2" => 2,
            "4" => 4,
            "8" => 8,
            _ => return None,
        };
        let (data, data_bits) = match letters {
            "sf" => ('s', 32),
            "si" => ('i', 32),
            "df" => ('d', 64),
            "di" => ('q', 64),
            _ => return None,
        };
        let bits = count * data_bits;
        return matches!(bits, 128 | 256).then_some((index_bits, data, bits));
    }
    let mut letters = rest.strip_prefix('.')?.strip_suffix(".512")?.chars();
    let (index, p, data) = (letters.next()?, letters.next()?, letters.next()?);
    (letters.next().is_none()
        && matches!(index, 'd' | 'q')
        && p == 'p'
        && matches!(data, 'i' | 'd' | 's' | 'q'))
    .then_some((if index == 'd' { 32 } else { 64 }, data, 512))
}

/// `llvm.x86.avx512.mask.gather.dpi.512(src, base, index, mask, scale)` and its kin as
/// `llvm.masked.gather` of the lanes' addresses `base + sext(index[i]) * scale` under its
/// `<N x i1>` mask, with `src` passing through: the masked memory rewrite keeps it for
/// `vpgatherdd` and the others (`isel/gather.rs` takes the addresses apart again).
fn rewrite_wide<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    let Some((index_bits, data_letter, bits)) = wide_name(&name) else {
        crate::raise::value_error(format!("Unknown gather intrinsic {name}"));
    };
    if !policy.features.contains(FeatureAVX512)
        || bits < 512 && !policy.features.contains(FeatureVLX)
    {
        let spelling = if bits == 512 { "avx512f" } else { "avx512vl" };
        crate::raise::value_error(format!("{name} requires the {spelling} target feature"));
    }
    let (element, mangled) = match data_letter {
        'i' => (LlvmType::Integer(32), "i32"),
        's' => (LlvmType::Float, "f32"),
        'd' => (LlvmType::Double, "f64"),
        _ => (LlvmType::Integer(64), "i64"),
    };
    let data_bits: u64 = if matches!(data_letter, 'i' | 's') {
        32
    } else {
        64
    };
    let lanes = bits / index_bits.max(data_bits);
    let result_type = vector(element.clone(), lanes.max(128 / data_bits));
    let data = vector(element, lanes);
    let index_type = vector(
        LlvmType::Integer(index_bits as u32),
        lanes.max(128 / index_bits),
    );
    let mask_type = vector(LlvmType::Integer(1), lanes);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let signature = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
            LlvmType::Function {
                result, variadic, ..
            } => Some((*result, variadic)),
            _ => None,
        },
        _ => None,
    };
    let arguments = cx.call_arguments(call);
    let argument_types: Vec<LlvmType> = arguments.iter().map(|&a| cx.value_type(a)).collect();
    if signature != Some((result_type.clone(), false))
        || argument_types
            != [
                result_type.clone(),
                pointer.clone(),
                index_type,
                mask_type.clone(),
                LlvmType::Integer(32),
            ]
    {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    let (mut source, base, mut index, mask, scale_value) = (
        arguments[0],
        arguments[1],
        arguments[2],
        arguments[3],
        arguments[4],
    );
    let scale = matchers::int_constant(cx.context, scale_value)
        .and_then(num_traits::ToPrimitive::to_i64)
        .filter(|scale| [1, 2, 4, 8].contains(scale));
    let Some(scale) = scale else {
        crate::raise::value_error(format!("{name} needs a constant scale of 1, 2, 4 or 8"));
    };
    let block = cx.block_of(call);
    source = low_lanes(cx, call, source, lanes);
    index = low_lanes(cx, call, index, lanes);
    if index_bits == 32 {
        index = cx.build_value(
            block,
            GenericOp::Sext,
            vector(LlvmType::Integer(64), lanes),
            &[index],
            Cast::new(),
        );
    }
    let pointers_type = vector(pointer, lanes);
    let pointers = cx.build_value(
        block,
        GenericOp::Gep,
        &pointers_type,
        &[base, index],
        crate::mir::generic::Gep::new(Type::Llvm(LlvmType::Integer((scale * 8) as u32).mir_text())),
    );
    let gather_type = LlvmType::Function {
        result: Box::new(data.clone()),
        parameters: vec![pointers_type, mask_type, data.clone()],
        variadic: false,
    };
    let state = optional_input_state(cx.context, call);
    let gather = cx.build_external_call(
        block,
        &format!("llvm.masked.gather.v{lanes}{mangled}.v{lanes}p0"),
        &gather_type,
        &[pointers, mask, source],
        state,
        None,
    );
    if state.is_some() {
        let old = state_result(cx.context, call);
        let new = state_result(cx.context, gather);
        cx.context.replace_uses_with(old, Some(new));
    }
    let old = cx.result(call);
    let mut value = cx.result(gather);
    if data != result_type {
        // The lanes above the gathered ones are zero.
        let zeros = build_constant(
            cx.context,
            cx.function,
            &Const::Text(data, "zeroinitializer".into()),
        );
        let all: Vec<u64> = (0..lanes_of(&result_type).0).collect();
        value = shuffle(cx, call, value, zeros, &all);
    }
    cx.context.replace_uses_with(old, Some(value));
    cx.context.invalidate_operation(call);
    true
}
