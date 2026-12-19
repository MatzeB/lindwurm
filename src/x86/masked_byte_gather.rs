//! Gather bytes from a masked load wider than a ZMM register through ZMM pieces (Python's
//! `x86/isel/masked_byte_gather.py`).
//!
//! The loop vectorizer reads one field of interleaved records as a masked load of all their bytes
//! that only the field's bytes are active in, and shuffles those out. For example F14VectorMap's
//! iteration over 16 records of 16 bytes:
//!
//! ```text
//! %all = call <241 x i8> @llvm.masked.load.v241i8.p0(ptr align 1 %p,
//!            <241 x i1> <true, false x 15, true, ...>, <241 x i8> poison)
//! %field = shufflevector <241 x i8> %all, <241 x i8> poison,
//!            <16 x i32> <240, 224, ..., 16, 0>
//! ```
//!
//! `rewrite_masked_memory()` (`isel/masked_memory.rs`) would load each byte on its own. On a CPU
//! that uses ZMM registers and has VBMI, as LLVM's x86 lowering does, `gather_masked_bytes()`
//! instead loads each 64 bytes that hold an active lane under its part of the mask (`<64 x i8>`
//! masked loads, `vmovdqu8` under a mask register), and puts the bytes each shuffle wants together
//! by two-source shuffles of those (`vpermt2b`), pair by pair, each byte at its place in the
//! result; a shuffle taking the low lanes of the last one gives the result.

use std::collections::BTreeMap;

use num_bigint::BigInt;

use super::features::FeatureVBMI;
use super::vector_policy::zmm_registers;
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{Const, ResultType, build, build_constant, build_poison};
use crate::isel::masked_memory::gcd;
use crate::isel::masked_memory::{constant_mask, masked_parts, masked_signature};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::state::{optional_input_state, state_result};
use crate::mir::{GenericOp, LlvmType, Type};

const CHUNK: usize = 64;
/// What a gathered shuffle may make: the bytes of an XMM, YMM or ZMM register.
const RESULT_LANES: [usize; 3] = [16, 32, 64];

/// Where each lane a shuffle wants is in a vector: lane of the result -> lane of the vector.
type Places = BTreeMap<usize, usize>;

fn vector(count: usize, bits: u32) -> LlvmType {
    LlvmType::Vector {
        count: count as u64,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

/// The rule (Python's `masked_byte_gather_rule`).
pub fn masked_byte_gather_rule<X: 'static>(policy: super::policy::X86Policy) -> RewriteRule<X> {
    RewriteRule::new("gather", move |cx, call| gather(&policy, cx, call))
        .on_callee_prefixes(&["llvm.masked.load."])
}

fn gather<X>(
    policy: &super::policy::X86Policy,
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
) -> bool {
    let features = &policy.features;
    if !features.contains(FeatureVBMI) || !zmm_registers(policy) {
        return false;
    }
    let Some(shuffles) = gathered_shuffles(cx, call) else {
        return false;
    };
    gather_masked_bytes(cx, call, &shuffles);
    true
}

/// The shuffles that read masked byte load `call`, where it is more than a ZMM register of bytes,
/// at most four, its mask is constant, and each of its readers is a shuffle of it alone into 16,
/// 32 or 64 bytes that reads only active lanes; none where any of that does not hold.
pub fn gathered_shuffles<X>(
    cx: &RewriteContext<'_, X>,
    call: OperationId,
) -> Option<Vec<OperationId>> {
    let parts = masked_parts(cx, call).ok()?;
    let LlvmType::Vector { count, element, .. } = &parts.ty else {
        return None;
    };
    let count = *count as usize;
    if parts.stored.is_some()
        || **element != LlvmType::Integer(8)
        || !(CHUNK < count && count <= 4 * CHUNK)
        || matchers::call_view(cx.context, call).is_none_or(|view| !view.bundles.is_empty())
    {
        return None;
    }
    let active = constant_mask(cx, parts.mask);
    let passthru = parts.passthru.expect("a pass-through");
    let active = active.filter(|_| {
        matchers::is_undef_or_poison(cx.context, passthru)
            || matchers::is_zeroinitializer(cx.context, passthru)
    })?;
    let mut shuffles = Vec::new();
    for &use_ in cx.context.value(cx.result(call)).uses() {
        let operand = cx.context.operand(use_);
        let OperandOwner::Operation(reader) = operand.owner else {
            return None;
        };
        if operand.number() != 0
            || cx.context.opcode(reader) != GenericOp::ShuffleVector.id()
            || !matchers::is_undef_or_poison(
                cx.context,
                matchers::data_inputs(cx.context, reader)[1],
            )
        {
            return None;
        }
        let lanes = matchers::vector_mask(cx.context, cx.result(reader))?;
        if !RESULT_LANES.contains(&lanes.len())
            || lanes.iter().any(|lane| lane.is_some_and(|l| !active[l]))
        {
            return None;
        }
        shuffles.push(reader);
    }
    (!shuffles.is_empty()).then_some(shuffles)
}

/// Replace masked byte load `call` and the `shuffles` that read it (`gathered_shuffles()`) by
/// masked loads of its 64-byte chunks and two-source shuffles of those.
pub fn gather_masked_bytes<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    shuffles: &[OperationId],
) {
    let parts = masked_parts(cx, call).expect("a masked load");
    let active = constant_mask(cx, parts.mask).expect("a constant mask");
    let LlvmType::Vector { count, .. } = parts.ty else {
        unreachable!("a vector");
    };
    let count = count as usize;
    let block = cx.block_of(call);
    let mut state = optional_input_state(cx.context, call);
    let chunk_type = vector(CHUNK, 8);
    let mut chunks: Vec<(usize, ValueId)> = Vec::new();
    for start in (0..count).step_by(CHUNK) {
        let lanes: Vec<bool> = (0..CHUNK)
            .map(|k| start + k < count && active[start + k])
            .collect();
        if !lanes.iter().any(|&l| l) {
            continue;
        }
        let mut address = parts.pointer;
        if start != 0 {
            let pointer_type = cx.value_type(parts.pointer);
            let LlvmType::Pointer { address_space } = pointer_type else {
                panic!("a pointer");
            };
            let bits = cx.layout.index_size_bits(address_space).unwrap_or(64) as u32;
            let offset = build_constant(
                cx.context,
                cx.function,
                &Const::Int(LlvmType::Integer(bits), BigInt::from(start)),
            );
            address = cx.build_value(
                block,
                GenericOp::PtrAdd,
                &pointer_type,
                &[parts.pointer, offset],
                crate::mir::generic::Plain,
            );
        }
        let mask_lanes: Vec<String> = lanes
            .iter()
            .map(|&l| format!("i1 {}", if l { "true" } else { "false" }))
            .collect();
        let chunk_mask = build_constant(
            cx.context,
            cx.function,
            &Const::Text(vector(CHUNK, 1), format!("<{}>", mask_lanes.join(", "))),
        );
        let (name, function_type) =
            masked_signature(cx, call, &chunk_type, &vector(CHUNK, 1), None);
        cx.declare_function(&name, &function_type);
        let mut arguments = vec![address];
        if let Some(align) = parts.align {
            let align = if start != 0 {
                gcd(align as u64, start as u64) as i64
            } else {
                align
            };
            arguments.push(build_constant(
                cx.context,
                cx.function,
                &Const::Int(LlvmType::Integer(32), BigInt::from(align)),
            ));
        }
        arguments.push(chunk_mask);
        arguments.push(build_poison(cx.context, cx.function, &chunk_type));
        // The callee's address, a definition nothing reads.
        build_constant(
            cx.context,
            cx.function,
            &Const::Global(LlvmType::Pointer { address_space: 0 }, name.clone()),
        );
        let mut fields = crate::mir::generic::Fields::new()
            .function_type(&function_type)
            .num_arguments(arguments.len());
        fields.set("callee_name", name);
        let properties =
            crate::isel::calls::build_call_properties(GenericOp::BuiltinCall, fields, None)
                .expect("a builtin call");
        let mut operands = arguments;
        if let Some(input) = state {
            operands.push(input);
        }
        let load = build(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            &operands,
            properties,
        );
        let value = cx.context.add_result(load, (&chunk_type).result_type());
        if state.is_some() {
            state = Some(cx.context.add_result(load, Type::State));
        }
        chunks.push((start, value));
    }
    for &shuffle in shuffles {
        let lanes = matchers::vector_mask(cx.context, cx.result(shuffle)).expect("a mask");
        let gathered = gathered(cx, call, &chunks, &lanes, shuffle);
        let old = cx.result(shuffle);
        cx.context.replace_uses_with(old, Some(gathered));
        cx.context.invalidate_operation(shuffle);
    }
    if let Some(state) = state {
        let old = state_result(cx.context, call);
        cx.context.replace_uses_with(old, Some(state));
    }
    cx.context.invalidate_operation(call);
}

/// The bytes `lanes` names, out of `chunks`: the chunks that hold any of them joined pair by
/// pair, each wanted byte at its lane of the result.
fn gathered<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    chunks: &[(usize, ValueId)],
    lanes: &[Option<usize>],
    shuffle: OperationId,
) -> ValueId {
    let block = cx.block_of(call);
    let mut pieces: Vec<(ValueId, Places)> = Vec::new();
    for &(start, chunk) in chunks {
        let places: Places = lanes
            .iter()
            .enumerate()
            .filter_map(|(k, lane)| {
                lane.filter(|&l| start <= l && l < start + CHUNK)
                    .map(|l| (k, l - start))
            })
            .collect();
        if !places.is_empty() {
            pieces.push((chunk, places));
        }
    }
    if pieces.len() == 1 {
        let (mut value, mut places) = pieces.pop().expect("a piece");
        if places.iter().any(|(k, place)| k != place) {
            value = shuffle_chunks(cx, call, (value, None), (&places, &Places::new()));
            places = places.keys().map(|&k| (k, k)).collect();
        }
        pieces = vec![(value, places)];
    }
    while pieces.len() > 1 {
        let mut joined = Vec::new();
        for pair in pieces.chunks(2) {
            if let [first, second] = pair {
                let value =
                    shuffle_chunks(cx, call, (first.0, Some(second.0)), (&first.1, &second.1));
                let places = first
                    .1
                    .keys()
                    .chain(second.1.keys())
                    .map(|&k| (k, k))
                    .collect();
                joined.push((value, places));
            }
        }
        if pieces.len() % 2 == 1 {
            joined.push(pieces.pop().expect("the last piece"));
        }
        pieces = joined;
    }
    let value = pieces[0].0;
    let ty = cx.value_type(cx.result(shuffle));
    let LlvmType::Vector { count, .. } = ty else {
        unreachable!("a vector");
    };
    if count as usize == CHUNK {
        return value;
    }
    let poison = build_poison(cx.context, cx.function, &vector(CHUNK, 8));
    let indices = indices(cx, &(0..count as usize).map(Some).collect::<Vec<_>>());
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        &ty,
        &[value, poison, indices],
        crate::mir::generic::Plain,
    )
}

/// A `<64 x i8>` shuffle of `sources` that puts lane `places.0[k]` of the first in lane k, and
/// lane `places.1[k]` of the second; the other lanes undefined.
fn shuffle_chunks<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    sources: (ValueId, Option<ValueId>),
    places: (&Places, &Places),
) -> ValueId {
    let mut lanes: Vec<Option<usize>> = vec![None; CHUNK];
    for (&k, &place) in places.0 {
        lanes[k] = Some(place);
    }
    for (&k, &place) in places.1 {
        lanes[k] = Some(CHUNK + place);
    }
    let chunk_type = vector(CHUNK, 8);
    let other = match sources.1 {
        Some(other) => other,
        None => build_poison(cx.context, cx.function, &chunk_type),
    };
    let indices = indices(cx, &lanes);
    let block = cx.block_of(call);
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        &chunk_type,
        &[sources.0, other, indices],
        crate::mir::generic::Plain,
    )
}

fn indices<X>(cx: &mut RewriteContext<'_, X>, lanes: &[Option<usize>]) -> ValueId {
    let text: Vec<String> = lanes
        .iter()
        .map(|lane| match lane {
            Some(l) => format!("i32 {l}"),
            None => "i32 poison".to_string(),
        })
        .collect();
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(vector(lanes.len(), 32), format!("<{}>", text.join(", "))),
    )
}
