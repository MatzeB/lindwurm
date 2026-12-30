//! Split integer memory accesses into power-of-two pieces.
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{ResultType, build_iconst, build_values};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::{
    GenericOp, LlvmType,
    generic::{BinOp, Cast, GenericProps, Load, Plain},
};
/// `(offset, bytes)` of the power-of-two pieces of `size` bytes, largest first, as LLVM splits a
/// load or store of a size no register access has.
fn byte_pieces(size: u32) -> Vec<(u32, u32)> {
    let (mut pieces, mut offset) = (Vec::new(), 0);
    for piece in [8, 4, 2, 1] {
        while size - offset >= piece {
            pieces.push((offset, piece));
            offset += piece;
        }
    }
    pieces
}

fn gcd_u64(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd_u64(b, a % b) }
}

/// A load or store of an integer of 17 to 63 bits other than 32, which no x86 instruction
/// accesses, as power-of-two pieces of its store size in the state chain, as LLVM legalizes it: a
/// load joins its pieces with zero extensions, shifts and ors, a store shifts its value down for
/// each. A width of no whole bytes goes through the integer of its store size: the load truncates
/// to it, the store zero-extends from it. A store of whole bytes that reads a truncation shifts
/// the truncated integer itself.
fn split_odd_memory<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> bool {
    let loading = cx.context.opcode(operation) == GenericOp::Load.id();
    let operands = cx.context.operation(operation).operands().to_vec();
    let original_value = if loading {
        cx.result(operation)
    } else {
        matchers::operand_value(cx.context, operands[0])
    };
    let LlvmType::Integer(original_bits) = cx.value_type(original_value) else {
        return false;
    };
    if !(16 < original_bits && original_bits < 64) || original_bits == 32 {
        return false;
    }
    let (volatile, ordering, align) = match matchers::generic(cx.context, operation) {
        GenericProps::Load(r) => (r.volatile, r.ordering.is_some(), r.align),
        GenericProps::Store(r) => (r.volatile, r.ordering.is_some(), r.align),
        _ => return false,
    };
    if volatile || ordering {
        panic!("Volatile or atomic i{original_bits} access is not split");
    }
    let typ = LlvmType::Integer(original_bits.div_ceil(8) * 8);
    let original = LlvmType::Integer(original_bits);
    let align = if align == 0 { 1 } else { align } as u64;
    let address = matchers::operand_value(cx.context, operands[if loading { 0 } else { 1 }]);
    let mut state = matchers::operand_value(cx.context, *operands.last().expect("a state operand"));
    let LlvmType::Integer(typ_bits) = typ else {
        unreachable!()
    };
    let mut stored_value = if loading || typ == original {
        original_value
    } else {
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &typ,
            &[original_value],
            Cast::new(),
        )
    };
    let mut stored_type = typ.clone();
    if !loading
        && typ == original
        && matchers::matches(cx.context, stored_value, &[GenericOp::Trunc])
    {
        let trunc = matchers::defining_op(cx.context, stored_value).expect("a truncation");
        let source = matchers::operand_value(cx.context, cx.context.operation(trunc).operands()[0]);
        let source_type = cx.value_type(source);
        if matches!(source_type, LlvmType::Integer(32 | 64)) {
            // Each piece truncates the shifted value before storing it. All bits it reads are
            // already below the original truncation.
            stored_value = source;
            stored_type = source_type;
        }
    }
    let pointer = cx.value_type(address);
    let mut value: Option<ValueId> = None;
    for (offset, size) in byte_pieces(typ_bits / 8) {
        let piece_type = LlvmType::Integer(size * 8);
        let piece_address = if offset == 0 {
            address
        } else {
            let offset = build_iconst(cx.context, cx.function, LlvmType::Integer(64), offset);
            cx.build_value(
                cx.block_of(operation),
                GenericOp::PtrAdd,
                &pointer,
                &[address, offset],
                Plain,
            )
        };
        let piece_align = if offset != 0 {
            gcd_u64(align, u64::from(offset))
        } else {
            align
        } as i64;
        let block = cx.block_of(operation);
        if loading {
            let [piece, after] = build_values(
                cx.context,
                block,
                GenericOp::Load,
                [(&piece_type).result_type(), crate::mir::Type::State],
                &[piece_address, state],
                Load {
                    align: piece_align,
                    ..Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            state = after;
            let mut part = cx.build_value(
                cx.block_of(operation),
                GenericOp::Zext,
                &typ,
                &[piece],
                Cast::new(),
            );
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &typ, offset * 8);
                part = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Shl,
                    &typ,
                    &[part, amount],
                    BinOp::new(),
                );
            }
            value = Some(match value {
                None => part,
                Some(v) => cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Or,
                    &typ,
                    &[v, part],
                    BinOp::new(),
                ),
            });
        } else {
            let mut stored = stored_value;
            if offset != 0 {
                let amount = build_iconst(cx.context, cx.function, &stored_type, offset * 8);
                stored = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Lshr,
                    &stored_type,
                    &[stored, amount],
                    BinOp::new(),
                );
            }
            stored = cx.build_value(
                cx.block_of(operation),
                GenericOp::Trunc,
                &piece_type,
                &[stored],
                Cast::new(),
            );
            state = build_values(
                cx.context,
                block,
                GenericOp::Store,
                [crate::mir::Type::State],
                &[stored, piece_address, state],
                crate::mir::generic::Store {
                    align: piece_align,
                    ..crate::mir::generic::Store::new()
                },
            )[0];
        }
    }
    if let Some(v) = value.filter(|_| typ != original) {
        value = Some(cx.build_value(
            cx.block_of(operation),
            GenericOp::Trunc,
            &original,
            &[v],
            Cast::new(),
        ));
    }
    let results = cx.context.operation(operation).results().to_vec();
    for result in results {
        if cx.context.value(result).ty == crate::mir::Type::State {
            cx.context.replace_uses_with(result, Some(state));
        } else {
            cx.context.replace_uses_with(result, value);
        }
    }
    cx.context.invalidate_operation(operation);
    true
}

pub(crate) fn rule_split_odd_memory<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("R_SPLIT_ODD_MEMORY", split_odd_memory)
        .on_operations(&[GenericOp::Load, GenericOp::Store])
}
