//! Combine exact byte accesses and integer fields before scalar legalization (Python's
//! `isel/byte_combine.py`).
//!
//! A target opts in with the largest profitable unaligned access. OR trees of zero-extended loads
//! tiling the bytes of a value become a wide load, optionally BSwap and ZExt. A leaf may already
//! be 2 or 4 bytes wide. Consecutive exclusive state chains storing slices of one integer become
//! a wide store. Only native and reversed byte orders of 2/4/8 bytes are accepted. Loads must
//! share an input state, or form an exclusive linear chain.
//!
//! A complete vector assembled from the byte/word/dword slices of one native integer is a
//! bitcast. The fields must exactly tile a 32- or 64-bit word in the layout's lane order;
//! partial, mixed-source and permuted fields stay intact. Shared intermediate vectors keep their
//! users. This local rewrite does not access memory and does not need the target's
//! unaligned-access limit.
use super::rewrite::{RewriteContext, matchers};
use super::store_merging::base_offset;
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build_values};
use crate::mir::Type;
use crate::mir::generic::{Cast, GenericProps, Load, Store};
use crate::mir::state::input_state;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

type Cx<'a, 'b, X> = &'a mut RewriteContext<'b, X>;

fn simple<X>(cx: &RewriteContext<'_, X>, access: OperationId) -> bool {
    match matchers::generic(cx.context, access) {
        GenericProps::Load(record) => !record.volatile && record.ordering.is_none(),
        GenericProps::Store(record) => !record.volatile && record.ordering.is_none(),
        _ => false,
    }
}

fn align_of<X>(cx: &RewriteContext<'_, X>, access: OperationId) -> i64 {
    let align = match matchers::generic(cx.context, access) {
        GenericProps::Load(record) => record.align,
        GenericProps::Store(record) => record.align,
        _ => 0,
    };
    if align == 0 { 1 } else { align }
}

fn same_base<X>(cx: &RewriteContext<'_, X>, a: ValueId, b: ValueId) -> bool {
    a == b
        || matches!(
            (matchers::global_symbol(cx.context, a), matchers::global_symbol(cx.context, b)),
            (Some(x), Some(y)) if x == y
        )
}

/// Whether one of `values` is computed from a result of `operations`, following operands of
/// every kind, states included.
pub fn depends_on<X>(
    cx: &RewriteContext<'_, X>,
    mut values: Vec<ValueId>,
    operations: &HashSet<OperationId>,
) -> bool {
    let mut seen = HashSet::default();
    while let Some(value) = values.pop() {
        if !seen.insert(value) {
            continue;
        }
        if let ValueProducer::Operation(owner) = cx.context.value(value).owner {
            if operations.contains(&owner) {
                return true;
            }
            values.extend(
                cx.context
                    .operation(owner)
                    .operands()
                    .iter()
                    .filter_map(|&o| cx.context.operand(o).value),
            );
        }
    }
    false
}

/// Offsets in least-to-most-significant byte order; whether they need a swap.
fn byte_order<X>(cx: &RewriteContext<'_, X>, offsets: &[i128]) -> Option<bool> {
    let start = *offsets.iter().min()?;
    let expected: Vec<i128> = (start..start + offsets.len() as i128).collect();
    let little = cx.layout.little_endian();
    if offsets == expected.as_slice() {
        return Some(!little);
    }
    if offsets.iter().eq(expected.iter().rev()) {
        return Some(little);
    }
    None
}

fn load_width<X>(cx: &RewriteContext<'_, X>, load: OperationId) -> u32 {
    match cx.value_type(cx.result(load)) {
        LlvmType::Integer(bits) => bits / 8,
        _ => unreachable!("a load of an integer"),
    }
}

fn uses_of<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> usize {
    cx.context.value(value).uses().len()
}

fn operand_n<X>(cx: &RewriteContext<'_, X>, op: OperationId, n: usize) -> ValueId {
    matchers::operand_value(cx.context, cx.context.operation(op).operands()[n])
}

/// The loads in significance order and the pure nodes in deletion order; the loads exactly tile
/// the low 2, 4 or 8 bytes of the result.
fn load_tree<X>(
    cx: &RewriteContext<'_, X>,
    root: OperationId,
) -> Option<(Vec<OperationId>, Vec<OperationId>)> {
    let root_result = cx.result(root);
    let LlvmType::Integer(width @ (16 | 32 | 64)) = cx.value_type(root_result) else {
        return None;
    };
    let block = cx.block_of(root);
    let mut pending = vec![root_result];
    let mut nodes = Vec::new();
    let mut leaves: HashMap<u32, OperationId> = HashMap::default();
    while let Some(mut value) = pending.pop() {
        let mut op = matchers::defining_op(cx.context, value)?;
        if cx.block_of(op) != block {
            return None;
        }
        if value != root_result && uses_of(cx, value) != 1 {
            return None;
        }
        if [GenericOp::Or.id(), GenericOp::Add.id()].contains(&cx.context.opcode(op)) {
            nodes.push(op);
            pending.extend(matchers::data_inputs(cx.context, op));
            if nodes.len() > 24 {
                return None;
            }
            continue;
        }
        let mut shift = 0u32;
        if cx.context.opcode(op) == GenericOp::Shl.id() {
            let amount = matchers::int_constant(cx.context, operand_n(cx, op, 1))
                .and_then(BigInt::to_i64)?;
            if amount < 0 || amount >= i64::from(width) || amount % 8 != 0 {
                return None;
            }
            shift = (amount / 8) as u32;
            nodes.push(op);
            value = operand_n(cx, op, 0);
            op = matchers::defining_op(cx.context, value)?;
            if uses_of(cx, value) != 1 {
                return None;
            }
        }
        if cx.context.opcode(op) != GenericOp::Zext.id() || cx.block_of(op) != block {
            return None;
        }
        nodes.push(op);
        let part = operand_n(cx, op, 0);
        let LlvmType::Integer(part_bits @ (8 | 16 | 32)) = cx.value_type(part) else {
            return None;
        };
        if !matchers::matches(cx.context, part, &[GenericOp::Load])
            || uses_of(cx, part) != 1
            || shift * 8 + part_bits > width
            || leaves.contains_key(&shift)
        {
            return None;
        }
        let load = matchers::defining_op(cx.context, part)?;
        if cx.block_of(load) != block || !simple(cx, load) {
            return None;
        }
        leaves.insert(shift, load);
    }
    let mut count = 0;
    let mut loads = Vec::new();
    let mut shifts: Vec<u32> = leaves.keys().copied().collect();
    shifts.sort_unstable();
    for shift in shifts {
        if shift != count {
            return None;
        }
        loads.push(leaves[&shift]);
        count += load_width(cx, leaves[&shift]);
    }
    matches!(count, 2 | 4 | 8).then_some((loads, nodes))
}

fn load_state<X>(cx: &RewriteContext<'_, X>, loads: &[OperationId]) -> Option<ValueId> {
    let mut states: Vec<ValueId> = Vec::new();
    for &load in loads {
        let state = input_state(cx.context, load);
        if !states.contains(&state) {
            states.push(state);
        }
    }
    if states.len() == 1 {
        return Some(states[0]);
    }
    // With parallel reads disabled, accept only a closed, linear read chain.
    let outputs: Vec<ValueId> = loads
        .iter()
        .map(|&l| *cx.context.operation(l).results().last().expect("a state"))
        .collect();
    let external: Vec<ValueId> = states
        .iter()
        .copied()
        .filter(|s| !outputs.contains(s))
        .collect();
    if external.len() != 1 {
        return None;
    }
    for state in states.iter().filter(|s| outputs.contains(s)) {
        let uses = cx.context.value(*state).uses();
        if uses.len() != 1 {
            return None;
        }
        match cx.context.operand(uses[0]).owner {
            OperandOwner::Operation(owner) if loads.contains(&owner) => {}
            _ => return None,
        }
    }
    Some(external[0])
}

/// A new operation in front of `anchor`; unlike the rewrite rules' `emit` its result takes no name.
fn make<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    op: GenericOp,
    operands: &[ValueId],
    ty: &LlvmType,
) -> ValueId {
    let properties = GenericProps::from_attributes(op.info().props, Default::default())
        .expect("a record without required fields");
    let block = cx.block_of(anchor);
    cx.build_value(block, op, ty, operands, properties)
}

fn offset_of(offset: &BigInt) -> Option<i128> {
    offset.to_i128()
}

fn combine_load<X>(cx: Cx<'_, '_, X>, root: OperationId, max_bytes: u32) -> bool {
    let Some((loads, nodes)) = load_tree(cx, root) else {
        return false;
    };
    let count: u32 = loads.iter().map(|&l| load_width(cx, l)).sum();
    if count > max_bytes {
        return false;
    }
    let addresses: Vec<(ValueId, BigInt)> = loads
        .iter()
        .map(|&l| {
            let pointer = matchers::data_inputs(cx.context, l)[0];
            base_offset(cx, pointer)
        })
        .collect();
    if !addresses
        .iter()
        .all(|(base, _)| same_base(cx, addresses[0].0, *base))
    {
        return false;
    }
    let little = cx.layout.little_endian();
    let mut offsets = Vec::new();
    let mut starts = Vec::new();
    for (&load, (_, offset)) in loads.iter().zip(&addresses) {
        let Some(offset) = offset_of(offset) else {
            return false;
        };
        starts.push(offset);
        let width = i128::from(load_width(cx, load));
        if little {
            offsets.extend((0..width).map(|byte| offset + byte));
        } else {
            offsets.extend((0..width).rev().map(|byte| offset + byte));
        }
    }
    let Some(swapped) = byte_order(cx, &offsets) else {
        return false;
    };
    let Some(state) = load_state(cx, &loads) else {
        return false;
    };
    let lowest = *offsets.iter().min().expect("offsets");
    let Some(index) = starts.iter().position(|&s| s == lowest) else {
        return false;
    };
    let first = loads[index];
    let pointer = matchers::data_inputs(cx.context, first)[0];
    let load_set: HashSet<OperationId> = loads.iter().copied().collect();
    if depends_on(cx, vec![pointer, state], &load_set) {
        return false;
    }
    let ty = LlvmType::Integer(8 * count);
    let align = align_of(cx, first);
    let block = cx.block_of(root);
    let [mut value, output] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [(&ty).result_type(), Type::State],
        &[pointer, state],
        Load {
            align,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    if swapped {
        value = make(cx, root, GenericOp::Bswap, &[value], &ty);
    }
    let result_type = cx.value_type(cx.result(root));
    if result_type != ty {
        value = make(cx, root, GenericOp::Zext, &[value], &result_type);
    }
    let old = cx.result(root);
    cx.context.replace_uses_with(old, Some(value));
    for node in nodes {
        cx.context.invalidate_operation(node);
    }
    // Disconnect all internal edges before erasing the serial case's loads.
    for &old in &loads {
        let state = *cx.context.operation(old).results().last().expect("a state");
        cx.context.replace_uses_with(state, Some(output));
    }
    for &old in &loads {
        for operand in cx.context.operation(old).operands().to_vec() {
            cx.context.set_operand(operand, None);
        }
    }
    for &old in &loads {
        cx.context.invalidate_operation(old);
    }
    true
}

/// One complete `bits`-wide field of an integer, and its field number.
fn integer_slice<X>(
    cx: &RewriteContext<'_, X>,
    mut value: ValueId,
    bits: u32,
) -> Option<(ValueId, u32)> {
    if cx.value_type(value) != LlvmType::Integer(bits)
        || !matchers::matches(cx.context, value, &[GenericOp::Trunc])
    {
        return None;
    }
    value = matchers::input_value(cx.context, value, 0);
    let mut shift = 0;
    if matchers::matches(cx.context, value, &[GenericOp::Lshr, GenericOp::Ashr]) {
        let amount =
            matchers::int_constant(cx.context, matchers::input_value(cx.context, value, 1))
                .and_then(BigInt::to_i64)?;
        let LlvmType::Integer(width) = cx.value_type(value) else {
            return None;
        };
        let bits = i64::from(bits);
        if amount < 0 || amount % bits != 0 || amount > i64::from(width) - bits {
            return None;
        }
        shift = (amount / bits) as u32;
        value = matchers::input_value(cx.context, value, 0);
    }
    Some((value, shift))
}

fn store_slice<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> Option<(ValueId, u32)> {
    if !simple(cx, store) {
        return None;
    }
    integer_slice(cx, matchers::data_inputs(cx.context, store)[0], 8)
}

/// Replace complete InsertElement reconstruction of a word with BitCast (Python's
/// `rewrite_integer_slices`).
///
/// Keep the scalar width native: this runs after vector type legalization, so introducing new
/// wide-integer/vector bridges here would be too late. Both logical and arithmetic shifts supply
/// identical complete fields.
pub fn rewrite_integer_slices<X>(cx: Cx<'_, '_, X>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let LlvmType::Vector {
        count,
        scalable: false,
        element,
    } = &ty
    else {
        return false;
    };
    let LlvmType::Integer(bits) = **element else {
        return false;
    };
    if ![8, 16, 32].contains(&bits) || *count < 2 {
        return false;
    }
    let count = *count;
    let Some(width) = u64::from(bits)
        .checked_mul(count)
        .filter(|width| [32, 64].contains(width))
    else {
        return false;
    };
    let little = cx.layout.little_endian();
    let mut value = result;
    let mut source: Option<ValueId> = None;
    let mut seen = HashSet::default();
    for _ in 0..count {
        if !matchers::matches(cx.context, value, &[GenericOp::InsertElement]) {
            return false;
        }
        let Some(index) =
            matchers::int_constant(cx.context, matchers::input_value(cx.context, value, 2))
                .and_then(BigInt::to_u64)
                .filter(|&index| index < count && !seen.contains(&index))
        else {
            return false;
        };
        let field = if little { index } else { count - 1 - index };
        let Some(part) = integer_slice(cx, matchers::input_value(cx.context, value, 1), bits)
        else {
            return false;
        };
        if u64::from(part.1) != field
            || cx.value_type(part.0) != LlvmType::Integer(width as u32)
            || source.is_some_and(|source| source != part.0)
        {
            return false;
        }
        source = Some(part.0);
        seen.insert(index);
        value = matchers::input_value(cx.context, value, 0);
    }
    let mut source = source.expect("a vector of at least two lanes");
    // Every lane is overwritten, regardless of the initial vector. Keep intermediate users, and
    // bypass bitcasts rather than moving an FP producer's bits through an integer register and
    // back to a vector.
    while matchers::matches(cx.context, source, &[GenericOp::Bitcast]) {
        source = matchers::input_value(cx.context, source, 0);
    }
    let replacement = if cx.value_type(source) == ty {
        super::rewrite::builder::Arg::Value(source)
    } else {
        let block = cx.block_of(operation);
        super::rewrite::builder::Arg::Value(cx.build_value(
            block,
            GenericOp::Bitcast,
            &ty,
            &[source],
            Cast::new(),
        ))
    };
    super::rewrite::builder::replace_pure(cx.context, operation, &replacement);
    true
}

fn merge_stores<X>(cx: Cx<'_, '_, X>, stores: &[OperationId]) -> bool {
    let count = stores.len() as u32;
    let mut parts = Vec::new();
    for &store in stores {
        let Some(part) = store_slice(cx, store) else {
            return false;
        };
        parts.push(part);
    }
    let mut source = parts[0].0;
    if parts.iter().any(|&(value, _)| value != source) {
        return false;
    }
    let mut shifts: Vec<u32> = parts.iter().map(|&(_, s)| s).collect();
    shifts.sort_unstable();
    if shifts != (0..count).collect::<Vec<_>>() {
        return false;
    }
    let addresses: Vec<(ValueId, BigInt)> = stores
        .iter()
        .map(|&s| {
            let pointer = matchers::data_inputs(cx.context, s)[1];
            base_offset(cx, pointer)
        })
        .collect();
    if !addresses
        .iter()
        .all(|(base, _)| same_base(cx, addresses[0].0, *base))
    {
        return false;
    }
    let mut ordered: Vec<(u32, i128)> = Vec::new();
    for ((_, offset), &(_, shift)) in addresses.iter().zip(&parts) {
        let Some(offset) = offset_of(offset) else {
            return false;
        };
        ordered.push((shift, offset));
    }
    ordered.sort_by_key(|&(shift, _)| shift);
    let offsets: Vec<i128> = ordered.iter().map(|&(_, o)| o).collect();
    let Some(swapped) = byte_order(cx, &offsets) else {
        return false;
    };
    let mut first = 0;
    for (index, (_, offset)) in addresses.iter().enumerate() {
        if offset < &addresses[first].1 {
            first = index;
        }
    }
    let first = stores[first];
    let pointer = matchers::data_inputs(cx.context, first)[1];
    let state = input_state(cx.context, *stores.last().expect("stores"));
    let store_set: HashSet<OperationId> = stores.iter().copied().collect();
    if depends_on(cx, vec![pointer, source, state], &store_set) {
        return false;
    }
    let anchor = stores[0];
    let ty = LlvmType::Integer(8 * count);
    if cx.value_type(source) != ty {
        source = make(cx, anchor, GenericOp::Trunc, &[source], &ty);
    }
    if swapped {
        source = make(cx, anchor, GenericOp::Bswap, &[source], &ty);
    }
    let align = align_of(cx, first);
    let block = cx.block_of(anchor);
    let output = build_values(
        cx.context,
        block,
        GenericOp::Store,
        [Type::State],
        &[source, pointer, state],
        Store {
            align,
            ..Store::new()
        },
    )[0];
    let old = cx.context.operation(anchor).results()[0];
    cx.context.replace_uses_with(old, Some(output));
    for &store in stores {
        cx.context.invalidate_operation(store);
    }
    true
}

/// Combine exact byte groups; the target limit also authorizes unaligned accesses.
pub fn combine_byte_accesses<X>(cx: Cx<'_, '_, X>, max_bytes: u32) -> bool {
    if max_bytes < 2 {
        return false;
    }
    let mut changed = false;
    for block in cx.blocks() {
        // Visit outer roots first so a 64-bit composition is not split in half.
        for op in cx
            .context
            .block(block)
            .operations()
            .to_vec()
            .into_iter()
            .rev()
        {
            if !cx.context.is_live(op) {
                continue;
            }
            if [GenericOp::Or.id(), GenericOp::Add.id()].contains(&cx.context.opcode(op)) {
                changed |= combine_load(cx, op, max_bytes);
            } else if cx.context.opcode(op) == GenericOp::Store.id() {
                let mut stores = vec![op];
                let mut state = input_state(cx.context, op);
                while stores.len() < max_bytes.min(8) as usize {
                    let ValueProducer::Operation(store) = cx.context.value(state).owner else {
                        break;
                    };
                    if cx.context.opcode(store) != GenericOp::Store.id() || uses_of(cx, state) != 1
                    {
                        break;
                    }
                    if cx.block_of(store) != block {
                        break;
                    }
                    stores.push(store);
                    state = input_state(cx.context, store);
                }
                for count in [8, 4, 2] {
                    if count <= stores.len() && merge_stores(cx, &stores[..count]) {
                        changed = true;
                        break;
                    }
                }
            }
        }
    }
    changed
}
