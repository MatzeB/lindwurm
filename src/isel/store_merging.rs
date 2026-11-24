//! Merge constant stores to adjacent bytes in unscheduled generic MIR (Python's
//! `isel/store_merging.py`).
//!
//! Run after GEP/constant-expression expansion and before scalar legalization.
//! [`merge_constant_stores`] takes the runs of stores of a block that follow one another along
//! exclusively used state edges, and merges the stores of constants that tile adjacent bytes of
//! one object, in address order, into stores of 2, 4 or 8 bytes up to the target's `max_bytes`,
//! or into one store of a zero vector of `zero_vector_bytes` where the target allows it. The
//! merged store takes the place of the last of its stores in the run; every store it moves past
//! must be disjoint from the stores that move (`memory_disambiguate::accesses_disjoint`).
//! Constants are integers, floating-point values, null pointers and zero vectors. Only little
//! endian layouts are supported.
use super::memory_disambiguate::{
    MemoryAddress, accesses_disjoint, address_difference, memory_address,
};
use super::rewrite::builder::{Arg, Const};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::generic::{Fields, GenericProps};
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::Zero;
use std::collections::HashSet;

/// Stores of a run taken together, which bounds the pairs of stores checked.
const MAX_RUN: usize = 64;
/// Widths of the merged integer stores, widest first.
const WIDTHS: [u64; 3] = [8, 4, 2];

/// Split constant PtrAdd offsets where index arithmetic cannot wrap narrowly.
pub fn base_offset<X>(cx: &RewriteContext<'_, X>, mut pointer: ValueId) -> (ValueId, BigInt) {
    let mut offset = BigInt::from(0);
    let LlvmType::Pointer { address_space } = cx.value_type(pointer) else {
        return (pointer, offset);
    };
    // Adding offsets across a narrow index wrap needs further reasoning.
    if cx.layout.index_size_bits(address_space).ok()
        != cx.layout.pointer_size_bits(address_space).ok()
    {
        return (pointer, offset);
    }
    while matchers::matches(cx.context, pointer, &[GenericOp::PtrAdd]) {
        let producer = matchers::defining_op(cx.context, pointer).expect("a ptr_add");
        let inputs = matchers::data_inputs(cx.context, producer);
        let Some(value) = matchers::int_constant(cx.context, inputs[1]) else {
            break;
        };
        offset += value;
        pointer = inputs[0];
    }
    (pointer, offset)
}

/// A store of the run: its position, address and size, and for a constant, its bytes as a
/// little-endian integer.
struct Store {
    position: usize,
    operation: OperationId,
    size: u64,
    bits: Option<BigInt>,
    address: Option<MemoryAddress>,
    offset: BigInt,
}

fn ordinary<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> bool {
    matches!(
        matchers::generic(cx.context, store),
        GenericProps::Store(record) if !record.volatile && record.ordering.is_none()
    )
}

fn is_store<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> bool {
    cx.context.opcode(operation) == GenericOp::Store.id()
}

/// The bytes of a constant stored in `size` bytes, if it fills them.
fn constant_bits<X>(cx: &RewriteContext<'_, X>, value: ValueId, size: u64) -> Option<BigInt> {
    let ty = cx.value_type(value);
    let llvm = ty.to_llvm()?;
    if cx.layout.size_in_bits(&llvm).ok()? != 8 * size {
        return None;
    }
    let mask = (BigInt::from(1) << (8 * size)) - 1;
    if let Some(constant) = matchers::int_constant(cx.context, value) {
        return Some(constant & mask);
    }
    if let Some(text) = matchers::float_constant(cx.context, value) {
        let bits = crate::llvm_text::floating::parse_floating_bits(&llvm, text)?;
        return Some(BigInt::from(bits) & mask);
    }
    if matchers::is_null_pointer(cx.context, value)
        || (matchers::is_zeroinitializer(cx.context, value)
            && matches!(ty, LlvmType::Vector { .. }))
    {
        return Some(BigInt::zero());
    }
    None
}

fn pointer<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> ValueId {
    matchers::data_inputs(cx.context, store)[1]
}

fn store<X>(cx: &RewriteContext<'_, X>, position: usize, operation: OperationId) -> Option<Store> {
    let value = matchers::data_inputs(cx.context, operation)[0];
    let size = cx
        .layout
        .store_size(&cx.value_type(value).to_llvm()?)
        .ok()?;
    let bits = constant_bits(cx, value, size);
    let address = match bits {
        Some(_) => memory_address(cx, pointer(cx, operation)),
        None => None,
    };
    Some(Store {
        position,
        operation,
        size,
        bits,
        address,
        offset: BigInt::zero(),
    })
}

/// The store of the block that alone reads the state `store` leaves.
fn next_store<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> Option<OperationId> {
    let &[use_] = cx.context.value(state_result(cx.context, store)).uses() else {
        return None;
    };
    let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
        return None;
    };
    (is_store(cx, user)
        && cx.context.operation(user).block == cx.context.operation(store).block
        && ordinary(cx, user))
    .then_some(user)
}

/// The block's runs of ordinary stores linked by exclusive state edges, in state order, of at
/// least two stores.
fn runs<X>(cx: &RewriteContext<'_, X>, block: BlockId) -> Vec<Vec<OperationId>> {
    let operations = cx.context.block(block).operations();
    let mut linked = HashSet::new();
    for &operation in operations {
        if is_store(cx, operation)
            && ordinary(cx, operation)
            && let Some(following) = next_store(cx, operation)
        {
            linked.insert(following);
        }
    }
    let mut runs = Vec::new();
    for &operation in operations {
        if !is_store(cx, operation) || !ordinary(cx, operation) || linked.contains(&operation) {
            continue;
        }
        let mut run = vec![operation];
        while let Some(following) = next_store(cx, *run.last().expect("a store")) {
            run.push(following);
        }
        if run.len() > 1 {
            runs.push(run);
        }
    }
    runs
}

/// The constant stores (positions in `run`) by object, each in address order, without stores
/// that overlap another one.
fn groups<X>(cx: &RewriteContext<'_, X>, run: &mut [Store]) -> Vec<Vec<usize>> {
    let mut groups: Vec<Vec<usize>> = Vec::new();
    for position in 0..run.len() {
        let Some(address) = &run[position].address else {
            continue;
        };
        let mut placed = None;
        for (number, group) in groups.iter().enumerate() {
            let first = run[group[0]].address.as_ref().expect("an address");
            if let Some(mut distance) = address_difference(cx, first, address) {
                if !(&distance >> (first.bits - 1)).is_zero() {
                    distance -= BigInt::from(1) << first.bits;
                }
                placed = Some((number, distance));
                break;
            }
        }
        match placed {
            Some((number, distance)) => {
                run[position].offset = distance;
                groups[number].push(position);
            }
            None => groups.push(vec![position]),
        }
    }
    let mut result = Vec::new();
    for mut group in groups {
        group.sort_by(|&a, &b| run[a].offset.cmp(&run[b].offset));
        if group
            .windows(2)
            .all(|pair| &run[pair[0]].offset + run[pair[0]].size <= run[pair[1]].offset)
        {
            result.push(group);
        }
    }
    result
}

/// Whether each store of `merged` may move down to the last of them: it is disjoint from every
/// other store it passes.
fn movable<X>(cx: &RewriteContext<'_, X>, merged: &[usize], run: &[Store]) -> bool {
    let last = *merged.iter().max().expect("stores");
    for &position in merged {
        let store = &run[position];
        for passed in run.iter().take(last).skip(position + 1) {
            if merged.contains(&passed.position) {
                continue;
            }
            if !accesses_disjoint(
                cx,
                pointer(cx, store.operation),
                store.size,
                pointer(cx, passed.operation),
                passed.size,
                Some((store.operation, passed.operation)),
            ) {
                return false;
            }
        }
    }
    true
}

/// Merges of address-adjacent stores, widest first from the left.
fn plan<X>(
    cx: &RewriteContext<'_, X>,
    group: &[usize],
    run: &[Store],
    max_bytes: u64,
    zero_vector_bytes: u64,
) -> Vec<Vec<usize>> {
    let mut plans = Vec::new();
    let mut widths = Vec::new();
    if zero_vector_bytes != 0 {
        widths.push(zero_vector_bytes);
    }
    widths.extend(WIDTHS);
    let mut start = 0;
    while start < group.len() {
        let mut taken = 0;
        for &width in &widths {
            if width > max_bytes.max(zero_vector_bytes) {
                continue;
            }
            let (mut end, mut size) = (start, 0);
            while end < group.len() && size < width {
                if end > start {
                    let previous = &run[group[end - 1]];
                    if run[group[end]].offset != &previous.offset + previous.size {
                        break;
                    }
                }
                size += run[group[end]].size;
                end += 1;
            }
            let parts = &group[start..end];
            if size != width || parts.len() < 2 {
                continue;
            }
            if width > max_bytes
                && parts
                    .iter()
                    .any(|&part| run[part].bits.as_ref().is_some_and(|bits| !bits.is_zero()))
            {
                continue;
            }
            if movable(cx, parts, run) {
                plans.push(parts.to_vec());
                taken = parts.len();
                break;
            }
        }
        start += taken.max(1);
    }
    plans
}

/// Replace the last of `parts` by one store of all their bytes, and bypass the others.
fn merge<X>(cx: &mut RewriteContext<'_, X>, parts: &[usize], run: &[Store]) {
    let last = run[*parts.iter().max().expect("stores")].operation;
    let first = &run[parts[0]];
    let address = pointer(cx, first.operation);
    let align = match matchers::generic(cx.context, first.operation) {
        GenericProps::Store(record) => record.align,
        _ => unreachable!("a store"),
    };
    let size: u64 = parts.iter().map(|&part| run[part].size).sum();
    for &part in parts {
        let operation = run[part].operation;
        if operation != last {
            let output = state_result(cx.context, operation);
            let input = input_state(cx.context, operation);
            cx.context.replace_uses_with(output, Some(input));
            cx.context.invalidate_operation(operation);
        }
    }
    let value = if size > 8 {
        let ty = LlvmType::Vector {
            count: size / 8,
            scalable: false,
            element: Box::new(LlvmType::Integer(64)),
        };
        Const::Text(ty, "zeroinitializer".to_string())
    } else {
        let mut bits = BigInt::zero();
        for &part in parts {
            let shift = 8 * (&run[part].offset - &first.offset);
            let shift = u64::try_from(shift).expect("an offset within the store");
            bits |= run[part].bits.as_ref().expect("a constant") << shift;
        }
        if !(&bits >> (8 * size - 1)).is_zero() {
            bits -= BigInt::from(1) << (8 * size);
        }
        Const::Int(LlvmType::Integer(8 * size as u32), bits)
    };
    let state = input_state(cx.context, last);
    let merged = cx
        .build(GenericOp::Store)
        .before(last)
        .fresh()
        .ty(&LlvmType::Void)
        .operand(Arg::Const(value))
        .operand(address)
        .state(state)
        .fields(Fields::new().align(align))
        .emit()
        .expect("a store");
    let (old, new) = (
        state_result(cx.context, last),
        state_result(cx.context, merged),
    );
    cx.context.replace_uses_with(old, Some(new));
    cx.context.invalidate_operation(last);
}

fn merge_run<X>(
    cx: &mut RewriteContext<'_, X>,
    operations: &[OperationId],
    max_bytes: u64,
    zero_vector_bytes: u64,
) -> bool {
    let mut run = Vec::new();
    for (position, &operation) in operations.iter().enumerate() {
        let Some(store) = store(cx, position, operation) else {
            return false;
        };
        run.push(store);
    }
    let mut plans = Vec::new();
    for group in groups(cx, &mut run) {
        plans.extend(plan(cx, &group, &run, max_bytes, zero_vector_bytes));
    }
    for parts in &plans {
        merge(cx, parts, &run);
    }
    !plans.is_empty()
}

/// Merge the constant stores of each run, preserving state order. `zero_vector_bytes` is the
/// size of a zero vector store that runs of zero bytes may merge into, beyond `max_bytes`.
pub fn merge_constant_stores<X>(
    cx: &mut RewriteContext<'_, X>,
    max_bytes: u32,
    zero_vector_bytes: u32,
) -> bool {
    if !cx.layout.little_endian() || max_bytes < 2 {
        return false;
    }
    let mut changed = false;
    for block in cx.blocks() {
        for run in runs(cx, block) {
            for window in run.chunks(MAX_RUN) {
                if window.len() > 1 {
                    changed |= merge_run(
                        cx,
                        window,
                        u64::from(max_bytes),
                        u64::from(zero_vector_bytes),
                    );
                }
            }
        }
    }
    changed
}
