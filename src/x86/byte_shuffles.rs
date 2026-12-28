//! Byte selections as one PSHUFB, before vector legalization (Python's
//! `x86/isel/byte_shuffles.py`).
//!
//! [`byte_shuffle_rule`], a rewrite rule for SSSE3, replaces a chain of at least two operations on
//! a 128-bit integer vector that each only move whole bytes, or clear them, by one `pshufb` of the
//! chain's source with a constant mask (`llvm.x86.ssse3.pshuf.b.128` between bitcasts). The
//! operations are `lshr` and `shl` by constants that are multiples of 8 and narrower than the
//! lane, `and` with a constant whose every byte is 0x00 or 0xff, and `shufflevector` of one vector
//! of the same type with an undefined or zero second operand. Every operation but the last must
//! be read once, by the next one, in the same block. A result byte is then a byte of the source or
//! zero, and the mask names that byte or sets bit 7; undefined bytes are zero too.
//!
//! The rule also takes an outer OR assembling byte columns from one byte vector.
//! Its mask can repeat bytes and supply zeroes.
//!
//! LLVM's DAG combine reads byte shifts and masks as shuffles with zeroing
//! (`getFauxShuffleMask()`) and merges a chain of them into one PSHUFB. The rule emits the target
//! intrinsic rather than a generic `shufflevector` with a zero vector, which the x86 shuffle
//! lowering would select as two PSHUFB and an OR. Wider vectors stay: a 256-bit PSHUFB only moves
//! bytes within each 128-bit half.
use super::features::{FeatureSSSE3, Features};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::builder::{Const, replace_pure};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::isel::vector_intrinsics::builtin_with;
use crate::isel::vector_legalize::constant_lane;
use crate::mir::{GenericOp, LlvmType};

const PSHUFB: &str = "llvm.x86.ssse3.pshuf.b.128";
/// A result byte: the number of a source byte, or one of these.
const ZERO: i32 = -1;
const UNDEF: i32 = -2;
const CHAIN: [GenericOp; 4] = [
    GenericOp::Lshr,
    GenericOp::Shl,
    GenericOp::And,
    GenericOp::ShuffleVector,
];
/// How many operations a chain is followed through.
const DEPTH: usize = 8;

fn bytes_type() -> LlvmType {
    LlvmType::Vector {
        count: 16,
        scalable: false,
        element: Box::new(LlvmType::Integer(8)),
    }
}

fn in_chain(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Option<GenericOp> {
    GenericOp::from_id(cx.context.opcode(operation)).filter(|op| CHAIN.contains(op))
}

/// PSHUFB for byte moves, masks and assembled columns, with SSSE3.
pub fn byte_shuffle_rule(features: &Features) -> RewriteRule<()> {
    let ssse3 = features.contains(FeatureSSSE3);
    RewriteRule::new("combine", move |cx, op| ssse3 && combine(cx, op))
        .on_operations(&CHAIN)
        .on_operations(&[GenericOp::Or])
}

fn combine(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let block = cx.context.operation(operation).block;
    if !bytes_vector(&ty) || extends(cx, result, block, &ty) {
        return false;
    }
    let traced = if cx.context.opcode(operation) == GenericOp::Or.id() {
        // Leave all columns visible to the outermost OR.
        let bytes = bytes_type();
        if ty == bytes
            || cx.context.value(result).uses().iter().any(|&use_| {
                matches!(cx.context.operand(use_).owner, OperandOwner::Operation(reader)
                if cx.context.opcode(reader) == GenericOp::Or.id())
            })
        {
            return false;
        }
        crate::isel::loaded_bytes::byte_columns(cx, operation, &bytes)
    } else {
        trace(cx, operation, &ty)
    };
    let Some((source, chain, selection)) = traced else {
        return false;
    };
    if chain.len() < 2 {
        // One shift, mask or PSHUFD is as cheap as PSHUFB.
        return false;
    }
    let bytes = bytes_type();
    let bytes_source = if cx.value_type(source) == bytes {
        source
    } else {
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Bitcast,
            &bytes,
            &[source],
            crate::mir::generic::Cast::new(),
        )
    };
    let lanes: Vec<String> = selection
        .iter()
        .map(|&byte| format!("i8 {}", if byte >= 0 { byte } else { -128 }))
        .collect();
    let mask = crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Text(bytes.clone(), format!("<{}>", lanes.join(", "))),
    );
    let shuffled = builtin_with(
        cx,
        operation,
        PSHUFB,
        &bytes,
        vec![bytes_source, mask],
        true,
    );
    let cast = cx.build_value(
        cx.block_of(operation),
        GenericOp::Bitcast,
        &ty,
        &[shuffled],
        crate::mir::generic::Cast::new(),
    );
    replace_pure(cx.context, operation, cast);
    for &dead in &chain[1..] {
        let unused = cx
            .context
            .operation(dead)
            .results()
            .iter()
            .all(|&r| cx.context.value(r).uses().is_empty());
        if unused {
            cx.context.invalidate_operation(dead);
        }
    }
    true
}

/// Whether `ty` is a 128-bit vector of integer lanes of whole bytes.
fn bytes_vector(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Vector { count, scalable: false, element }
        if matches!(**element, LlvmType::Integer(bits)
            if [8, 16, 32, 64].contains(&bits) && u64::from(bits) * count == 128))
}

/// Whether the one reader of `value`, defined in `block`, would take it into its own chain: the
/// rule then starts there instead.
fn extends(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    block: Option<crate::ir::BlockId>,
    ty: &LlvmType,
) -> bool {
    let uses = cx.context.value(value).uses();
    if uses.len() != 1 {
        return false;
    }
    let OperandOwner::Operation(reader) = cx.context.operand(uses[0]).owner else {
        return false;
    };
    in_chain(cx, reader).is_some()
        && cx.context.operation(reader).block == block
        && cx.value_type(cx.result(reader)) == *ty
        && step(cx, reader, ty).is_some()
}

/// The source of the chain ending at `root`, its operations from `root` up, and for each result
/// byte the source byte or `ZERO`/`UNDEF`; none where `root` is no such chain.
fn trace(
    cx: &RewriteContext<'_, ()>,
    root: OperationId,
    ty: &LlvmType,
) -> Option<(ValueId, Vec<OperationId>, Vec<i32>)> {
    let root_block = cx.context.operation(root).block;
    let mut chain = Vec::new();
    let mut tables: Vec<Vec<i32>> = Vec::new();
    let mut source = None;
    let mut operation = root;
    while chain.len() < DEPTH {
        let Some((input, table)) = step(cx, operation, ty) else {
            break;
        };
        source = Some(input);
        chain.push(operation);
        tables.push(table);
        let owner = matchers::defining_op(cx.context, input);
        let Some(owner) = owner.filter(|&owner| {
            cx.context.value(input).uses().len() == 1
                && cx.context.operation(owner).block == root_block
                && in_chain(cx, owner).is_some()
        }) else {
            break;
        };
        operation = owner;
    }
    let source = source?;
    if matchers::matches(cx.context, source, &[GenericOp::Constant]) {
        return None;
    }
    let mut selection = Vec::new();
    for byte in 0..16 {
        let mut byte = byte;
        for table in &tables {
            byte = table[byte as usize];
            if byte < 0 {
                break;
            }
        }
        selection.push(byte);
    }
    Some((source, chain, selection))
}

/// For an operation of the chain: its vector input and, for each result byte, the input byte it
/// is or `ZERO`/`UNDEF`; none otherwise.
fn step(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    ty: &LlvmType,
) -> Option<(ValueId, Vec<i32>)> {
    let name = in_chain(cx, operation)?;
    if cx.value_type(cx.result(operation)) != *ty {
        return None;
    }
    let LlvmType::Vector { count: lanes, .. } = ty else {
        return None;
    };
    let lanes = *lanes as i32;
    let size = 16 / lanes;
    let inputs = matchers::data_inputs(cx.context, operation);
    if name == GenericOp::ShuffleVector {
        let (first, second) = (inputs[0], inputs[1]);
        let mask = matchers::vector_mask(cx.context, cx.result(operation))?;
        if cx.value_type(first) != *ty {
            return None;
        }
        let zero_second = matchers::matches(cx.context, second, &[GenericOp::Constant])
            && matchers::is_zeroinitializer(cx.context, second);
        if !(matchers::is_undef_or_poison(cx.context, second) || zero_second) {
            return None;
        }
        let mut table = Vec::new();
        for lane in mask {
            for k in 0..size {
                table.push(match lane {
                    None => UNDEF,
                    Some(lane) if (lane as i32) < lanes => lane as i32 * size + k,
                    Some(_) if zero_second => ZERO,
                    Some(_) => UNDEF,
                });
            }
        }
        return Some((first, table));
    }
    let (mut value, mut constant) = (inputs[0], inputs[1]);
    if name == GenericOp::And && matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        std::mem::swap(&mut value, &mut constant);
    }
    if !matchers::matches(cx.context, constant, &[GenericOp::Constant])
        || cx.value_type(value) != *ty
    {
        return None;
    }
    let bits = size * 8;
    let mut table = Vec::new();
    for lane in 0..lanes {
        let number = match constant_lane(cx, constant, lane as u64) {
            Const::Undef(_) | Const::Poison(_) => {
                if name != GenericOp::And {
                    return None;
                }
                table.extend(std::iter::repeat_n(ZERO, size as usize));
                continue;
            }
            Const::Int(_, number) => number,
            _ => return None,
        };
        let modulus = num_bigint::BigInt::from(1) << bits;
        let amount = ((number % &modulus) + &modulus) % &modulus;
        let amount: u64 = u64::try_from(&amount).expect("a lane of at most 64 bits");
        for k in 0..size {
            if name == GenericOp::And {
                let byte = (amount >> (8 * k)) & 0xFF;
                if byte != 0 && byte != 0xFF {
                    return None;
                }
                table.push(if byte != 0 { lane * size + k } else { ZERO });
                continue;
            }
            if !amount.is_multiple_of(8) || amount >= bits as u64 {
                return None;
            }
            let shift = (amount / 8) as i32;
            let moved = if name == GenericOp::Lshr {
                k + shift
            } else {
                k - shift
            };
            table.push(if (0..size).contains(&moved) {
                lane * size + moved
            } else {
                ZERO
            });
        }
    }
    Some((value, table))
}
