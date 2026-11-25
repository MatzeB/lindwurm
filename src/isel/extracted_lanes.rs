//! Integer lanes of a small loaded vector, read through one integer word (Python's
//! `isel/extracted_lanes.py`).
//!
//! [`rule_load_word_for_lanes`] rewrites the readers of a plain load of an integer vector of 16,
//! 32 or 64 bits in all, `<2 x i32>` say, where scalar code in the load's block reads its lanes
//! and no vector reader stands there: the loaded vector is frozen and cast to the integer of its
//! size, each `extractelement` at a constant index becomes a shift and a truncation of that word,
//! and the other readers take the word cast back to the vector. The load stays the one access of
//! its bytes; x86 selects it as a load into a general register, the lanes as a copy and a shift,
//! and the vector as a move from that register, which code placement sinks to the block that
//! needs it.
//!
//! An integer lane taken out of a vector register crosses to the general registers, a `movd` or
//! `pextr` with about three cycles of latency. Loading the lanes on their own beside the vector
//! load is worse where the bytes miss the first-level cache: every further load of the line waits
//! for the same fill. So the rewrite never adds a load.
//!
//! The freeze keeps the cast sound: a poison lane would make the whole word poison, and the other
//! lane with it. A vector with a vector reader in the load's block stays as it is, as does one
//! whose lanes are read only in other blocks, where placement puts each extract next to its
//! reader.
use super::rewrite::builder::{Arg, Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::ir::{OperandId, OperandOwner, OperationId, ValueId};
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

/// Whether `use_` reads in `block`: an operation there or an edge that leaves it.
fn in_block(cx: &RewriteContext<'_, ()>, use_: OperandId, block: crate::ir::BlockId) -> bool {
    match cx.context.operand(use_).owner {
        OperandOwner::Edge(edge) => cx.context.edge(edge).source == block,
        OperandOwner::Operation(owner) => cx.context.operation(owner).block == Some(block),
    }
}

/// The lane that `use_` of a vector of `count` lanes extracts at a constant index, none for any
/// other reader.
fn lane(cx: &RewriteContext<'_, ()>, use_: OperandId, count: u64) -> Option<u64> {
    let operand = cx.context.operand(use_);
    let OperandOwner::Operation(owner) = operand.owner else {
        return None;
    };
    if operand.number != 0 || cx.context.opcode(owner) != GenericOp::ExtractElement.id() {
        return None;
    }
    let index = matchers::int_constant(cx.context, matchers::data_inputs(cx.context, owner)[1])?;
    let index = u64::try_from(index).ok()?;
    (index < count).then_some(index)
}

/// Whether the lane that the extract of `use_` takes is read in `block`.
fn read_in_block(cx: &RewriteContext<'_, ()>, use_: OperandId, block: crate::ir::BlockId) -> bool {
    let OperandOwner::Operation(extract) = cx.context.operand(use_).owner else {
        unreachable!("an extract reads the lane");
    };
    let result = cx.context.operation(extract).results()[0];
    cx.context
        .value(result)
        .uses()
        .iter()
        .any(|&reader| in_block(cx, reader, block))
}

fn load_word(cx: &mut RewriteContext<'_, ()>, extract: OperationId) -> bool {
    let vector: ValueId = matchers::data_inputs(cx.context, extract)[0];
    let Some(load) = matchers::defining_op(cx.context, vector) else {
        return false;
    };
    if cx.context.opcode(load) != GenericOp::Load.id() {
        return false;
    }
    let GenericProps::Load(properties) = matchers::generic(cx.context, load) else {
        return false;
    };
    let plain = !properties.volatile
        && properties.ordering.is_none()
        && properties.memory_bits.is_none()
        && !properties.elementwise;
    let typ = cx.value_type(vector);
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &typ
    else {
        return false;
    };
    let LlvmType::Integer(lane_bits) = **element else {
        return false;
    };
    let count = *count;
    if count < 2 || lane_bits % 8 != 0 || !cx.layout.little_endian() || !plain {
        return false;
    }
    let bits = u64::from(lane_bits) * count;
    let store_bits = typ
        .to_llvm()
        .and_then(|t| cx.layout.store_size(&t).ok())
        .map(|size| size * 8);
    if ![16, 32, 64].contains(&bits) || store_bits != Some(bits) {
        return false;
    }
    let block = cx.context.operation(load).block.expect("a placed load");
    let lanes: Vec<(OperandId, Option<u64>)> = cx
        .context
        .value(vector)
        .uses()
        .to_vec()
        .into_iter()
        .map(|use_| (use_, lane(cx, use_, count)))
        .collect();
    // Scalar code in the load's block reads a lane, and no reader there takes the vector.
    if !lanes
        .iter()
        .any(|&(use_, index)| index.is_some() && read_in_block(cx, use_, block))
        || lanes
            .iter()
            .any(|&(use_, index)| index.is_none() && in_block(cx, use_, block))
    {
        return false;
    }
    let word_type = LlvmType::Integer(bits as u32);
    let lane_type = LlvmType::Integer(lane_bits);
    let frozen = cx
        .build(GenericOp::Freeze)
        .ty(&typ)
        .operand(vector)
        .at_end(block)
        .emit()
        .expect("a freeze");
    let word = cx
        .build(GenericOp::Bitcast)
        .ty(&word_type)
        .operand(frozen)
        .at_end(block)
        .emit()
        .expect("a bitcast");
    let word = cx.result(word);
    let mut back: Option<ValueId> = None;
    for (use_, index) in lanes {
        let Some(index) = index else {
            let back = *back.get_or_insert_with(|| {
                let op = cx
                    .build(GenericOp::Bitcast)
                    .ty(&typ)
                    .operand(word)
                    .at_end(block)
                    .emit()
                    .expect("a bitcast");
                cx.result(op)
            });
            cx.context.set_operand(use_, Some(back));
            continue;
        };
        let OperandOwner::Operation(reader) = cx.context.operand(use_).owner else {
            unreachable!("an extract reads the lane");
        };
        let reader_block = cx
            .context
            .operation(reader)
            .block
            .expect("a placed extract");
        let mut shifted = word;
        if index != 0 {
            let amount = Arg::Const(Const::Int(
                word_type.clone(),
                BigInt::from(index * u64::from(lane_bits)),
            ));
            let op = cx
                .build(GenericOp::Lshr)
                .ty(&word_type)
                .operands([Arg::Value(word), amount])
                .at_end(reader_block)
                .emit()
                .expect("a shift");
            shifted = cx.result(op);
        }
        let lane = cx
            .build(GenericOp::Trunc)
            .ty(&lane_type)
            .operand(shifted)
            .at_end(reader_block)
            .emit()
            .expect("a truncation");
        replace_pure(cx.context, reader, &Arg::Op(lane));
    }
    true
}

/// The rule of this module (see its documentation).
pub fn rule_load_word_for_lanes() -> RewriteRule<()> {
    RewriteRule::new(load_word).on_operations(&[GenericOp::ExtractElement])
}
