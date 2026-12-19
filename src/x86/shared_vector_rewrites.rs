//! Sharing between paired vector operations (Python `x86/isel/shuffle_rewrites.py` and
//! `x86/isel/packed_extracts.py`).
//!
//! The ordinary shuffle planner minimizes one output at a time. A pair of full-vector
//! interleaves instead shares its within-lane unpacks, then concatenates their low or high
//! halves; selection recognizes all four shuffles independently. Paired signed lane reads of a
//! `<2 x i32>` go through one native integer word.

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::build_iconst;
use crate::isel::generic_rewrite::{GenericExtra, replace};
use crate::isel::rewrite::builder::Const;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::Plain;
use crate::mir::{GenericOp, LlvmType};

type Cx<'a, 'b> = &'a mut RewriteContext<'b, GenericExtra>;

fn shuffle(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    first: ValueId,
    second: ValueId,
    ty: &LlvmType,
    mask: &[usize],
) -> ValueId {
    let indices: Vec<String> = mask.iter().map(|i| format!("i32 {i}")).collect();
    let constant = Const::Text(
        LlvmType::Vector {
            count: mask.len() as u64,
            scalable: false,
            element: Box::new(LlvmType::Integer(32)),
        },
        format!("<{}>", indices.join(", ")),
    );
    let mask = crate::isel::generic_build::build_constant(cx.context, cx.function, &constant);
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::ShuffleVector,
        ty,
        &[first, second, mask],
        Plain,
    )
}

/// The earlier of two operations of one block.
fn earlier(cx: &RewriteContext<'_, GenericExtra>, a: OperationId, b: OperationId) -> OperationId {
    let block = cx.context.operation(a).block.expect("a block");
    let operations = cx.context.block(block).operations();
    let position = |op: OperationId| operations.iter().position(|&o| o == op);
    if position(a) <= position(b) { a } else { b }
}

/// Two complementary interleaves share two in-lane unpacks.
///
/// For fixed 256-bit a/b of 8/16/32/64-bit lanes, zip their low and high halves using
/// unpacklo/unpackhi in each 128-bit lane, then concatenate the low/high halves of those common
/// values. Both fully defined shuffle masks must be in one block: each output is three
/// instructions alone, but four rather than six together. Lane-wise composition preserves
/// poison/undef without reading an unselected lane.
fn shared_ymm_interleaves(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let inputs = matchers::data_inputs(cx.context, operation);
    let (first, second) = (inputs[0], inputs[1]);
    let ty = cx.value_type(first);
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = &ty
    else {
        return false;
    };
    if *scalable
        || cx.value_type(second) != ty
        || cx.value_type(cx.result(operation)) != ty
        || first == second
    {
        return false;
    }
    let width = match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Integer(bits) => bits,
        LlvmType::Pointer { address_space: 0 } => 64,
        _ => return false,
    };
    let lanes = *count as usize;
    if ![8, 16, 32, 64].contains(&width) || width as usize * lanes != 256 {
        return false;
    }
    let half = lanes / 2;
    let low_mask: Vec<usize> = (0..half).flat_map(|i| [i, lanes + i]).collect();
    let high_mask: Vec<usize> = low_mask.iter().map(|lane| lane + half).collect();
    let mask_of = |cx: &RewriteContext<'_, GenericExtra>, op: OperationId| {
        matchers::vector_mask(cx.context, cx.result(op))
            .and_then(|mask| mask.into_iter().collect::<Option<Vec<usize>>>())
    };
    let Some(mask) = mask_of(cx, operation) else {
        return false;
    };
    if mask != low_mask && mask != high_mask {
        return false;
    }
    let other_mask = if mask == low_mask {
        &high_mask
    } else {
        &low_mask
    };
    let block = cx.context.operation(operation).block;
    let mut companion = None;
    for &use_ in cx.context.value(first).uses() {
        let operand = cx.context.operand(use_);
        let OperandOwner::Operation(candidate) = operand.owner else {
            continue;
        };
        if operand.number() != 0 {
            continue;
        }
        if cx.context.opcode(candidate) == GenericOp::ShuffleVector.id()
            && cx.context.operation(candidate).block == block
            && matchers::data_inputs(cx.context, candidate).get(1) == Some(&second)
            && mask_of(cx, candidate).as_ref() == Some(other_mask)
        {
            companion = Some(candidate);
            break;
        }
    }
    let Some(companion) = companion else {
        return false;
    };
    let (low, high) = if mask == low_mask {
        (operation, companion)
    } else {
        (companion, operation)
    };
    let anchor = earlier(cx, low, high);
    let unpack_low: Vec<usize> = [0, half]
        .into_iter()
        .flat_map(|start| (start..start + half / 2).flat_map(|i| [i, lanes + i]))
        .collect();
    let unpack_high: Vec<usize> = unpack_low.iter().map(|lane| lane + half / 2).collect();
    let left = shuffle(cx, anchor, first, second, &ty, &unpack_low);
    let right = shuffle(cx, anchor, first, second, &ty, &unpack_high);
    let concatenate: Vec<usize> = (0..half).chain(lanes..lanes + half).collect();
    let lower = shuffle(cx, anchor, left, right, &ty, &concatenate);
    let upper_mask: Vec<usize> = concatenate.iter().map(|i| i + half).collect();
    let upper = shuffle(cx, anchor, left, right, &ty, &upper_mask);
    replace(cx, low, lower);
    replace(cx, high, upper);
    true
}

/// `R_SHARED_YMM_INTERLEAVES`, for targets with AVX2.
pub fn rule_shared_ymm_interleaves(avx2: bool) -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SHARED_YMM_INTERLEAVES", move |cx: Cx<'_, '_>, op| {
        avx2 && shared_ymm_interleaves(cx, op)
    })
    .on_operations(&[GenericOp::ShuffleVector])
}

/// The vector and lane of `sext i64 (extractelement <2 x i32> vector, lane)` whose extraction
/// has no other user.
fn signed_lane(
    cx: &RewriteContext<'_, GenericExtra>,
    operation: OperationId,
) -> Option<(ValueId, usize)> {
    if cx.context.opcode(operation) != GenericOp::Sext.id()
        || cx.value_type(cx.result(operation)) != LlvmType::Integer(64)
    {
        return None;
    }
    let lane = matchers::data_inputs(cx.context, operation)[0];
    if !matchers::matches(cx.context, lane, &[GenericOp::ExtractElement])
        || cx.context.value(lane).uses().len() != 1
    {
        return None;
    }
    let extract = matchers::defining_op(cx.context, lane)?;
    let inputs = matchers::data_inputs(cx.context, extract);
    let (vector, index) = (inputs[0], inputs[1]);
    let LlvmType::Vector {
        count: 2, element, ..
    } = cx.value_type(vector)
    else {
        return None;
    };
    if *element != LlvmType::Integer(32) {
        return None;
    }
    let number = matchers::int_constant(cx.context, index)?;
    if *number == 0.into() {
        Some((vector, 0))
    } else if *number == 1.into() {
        Some((vector, 1))
    } else {
        None
    }
}

/// Two `sext(extractelement <2 x i32>, 0/1)` share a bitcast to i64.
///
/// `low = sext(trunc(word))`, `high = ashr(word, 32)`, where `word = bitcast(freeze(vector))`.
/// Both reads must occur in one block, each extraction has only its extension as a user, and
/// the target is little-endian with native 64-bit integer/vector transfers. Freezing the vector
/// prevents poison in one lane from contaminating the other through the whole-word bitcast; it
/// refines, rather than invents, lane values.
fn shared_packed_signed_extracts(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let Some((vector, index)) = signed_lane(cx, operation) else {
        return false;
    };
    if !cx.layout.little_endian() {
        return false;
    }
    let block = cx.context.operation(operation).block;
    let mut companion = None;
    for &use_ in cx.context.value(vector).uses() {
        let operand = cx.context.operand(use_);
        let OperandOwner::Operation(extract) = operand.owner else {
            continue;
        };
        if operand.number() != 0 || cx.context.opcode(extract) != GenericOp::ExtractElement.id() {
            continue;
        }
        let lane = cx.result(extract);
        let [reader] = cx.context.value(lane).uses() else {
            continue;
        };
        let OperandOwner::Operation(extension) = cx.context.operand(*reader).owner else {
            continue;
        };
        if cx.context.operation(extension).block == block
            && signed_lane(cx, extension) == Some((vector, 1 - index))
        {
            companion = Some(extension);
            break;
        }
    }
    let Some(companion) = companion else {
        return false;
    };
    let (low, high) = if index == 0 {
        (operation, companion)
    } else {
        (companion, operation)
    };
    let anchor = earlier(cx, low, high);
    let i64 = LlvmType::Integer(64);
    let vector_type = cx.value_type(vector);
    let frozen = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Freeze,
        &vector_type,
        &[vector],
        crate::mir::generic::Plain,
    );
    let word = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Bitcast,
        &i64,
        &[frozen],
        crate::mir::generic::Cast::new(),
    );
    let narrow = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Trunc,
        LlvmType::Integer(32),
        &[word],
        crate::mir::generic::Cast::new(),
    );
    let lower = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Sext,
        &i64,
        &[narrow],
        crate::mir::generic::Cast::new(),
    );
    let amount = build_iconst(cx.context, cx.function, &i64, 32);
    let upper = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Ashr,
        &i64,
        &[word, amount],
        crate::mir::generic::BinOp::new(),
    );
    replace(cx, low, lower);
    replace(cx, high, upper);
    true
}

/// `R_SHARED_PACKED_SIGNED_EXTRACTS`.
pub fn rule_shared_packed_signed_extracts() -> RewriteRule<GenericExtra> {
    RewriteRule::new("R_SHARED_PACKED_SIGNED_EXTRACTS", |cx: Cx<'_, '_>, op| {
        shared_packed_signed_extracts(cx, op)
    })
    .on_operations(&[GenericOp::Sext])
}
