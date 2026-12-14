//! Merge constant stores to adjacent bytes in unscheduled generic MIR (Python's
//! `isel/store_merging.py`).
//!
//! Run after GEP/constant-expression expansion and before scalar legalization.
//! [`merge_constant_stores`] takes the runs of stores of a block that follow one another along
//! exclusively used state edges, and merges the stores of constants that tile adjacent bytes of
//! one object, in address order, into stores of 2, 4 or 8 bytes up to the target's `max_bytes`,
//! a zero vector, or repeated vector constants. The
//! merged store takes the place of the last of its stores in the run; every store it moves past
//! must be disjoint from the stores that move (`memory_disambiguate::accesses_disjoint`).
//! Constants are integers, floating-point values, null pointers and zero vectors. Only little
//! endian layouts are supported.
//!
//! [`merge_field_copies`] copies two adjacent fields of one type, each loaded and stored on its
//! own, as one vector.
use super::memory_disambiguate::{
    MemoryAddress, accesses_disjoint, address_difference, memory_address, unordered_load,
};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{ResultType, build_values};
use crate::mir::Type;
use crate::mir::generic::GenericProps;
use crate::mir::generic::Load;
use crate::mir::state::{input_state, state_result};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::Zero;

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
    if cx.layout.size_in_bits(&llvm.types, llvm.get()).ok()? != 8 * size {
        return None;
    }
    let mask = (BigInt::from(1) << (8 * size)) - 1;
    if let Some(constant) = matchers::int_constant(cx.context, value) {
        return Some(constant & mask);
    }
    if let Some(text) = matchers::float_constant(cx.context, value) {
        let bits = crate::llvm_text::floating::parse_floating_bits(llvm.get(), text)?;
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
    let llvm = cx.value_type(value).to_llvm()?;
    let size = cx.layout.store_size(&llvm.types, llvm.get()).ok()?;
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
    let mut linked = HashSet::default();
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

/// The stores from `start` on that tile exactly `width` bytes, if any.
fn tile<'a>(group: &'a [usize], run: &[Store], start: usize, width: u64) -> &'a [usize] {
    let (mut end, mut size) = (start, 0);
    while end < group.len() && size < width {
        if end > start {
            let previous = &run[group[end - 1]];
            if run[group[end]].offset != &previous.offset + previous.size {
                return &[];
            }
        }
        size += run[group[end]].size;
        end += 1;
    }
    if size == width {
        &group[start..end]
    } else {
        &[]
    }
}

/// The bits the stores write together, the first store's lowest.
fn combined_bits(parts: &[usize], run: &[Store]) -> BigInt {
    let mut bits = BigInt::zero();
    for &part in parts {
        let shift = 8 * (&run[part].offset - &run[parts[0]].offset);
        let shift = u64::try_from(shift).expect("an offset within the store");
        bits |= run[part].bits.as_ref().expect("a constant") << shift;
    }
    bits
}

/// The bits of a vector tile worth its constant: at least three scalar stores per vector pay for
/// its materialization. Zero otherwise.
fn pattern_bits(parts: &[usize], run: &[Store]) -> BigInt {
    if parts.len() >= 3 && parts.iter().all(|&part| run[part].size <= 8) {
        combined_bits(parts, run)
    } else {
        BigInt::zero()
    }
}

/// The target's widths for merged stores, in bytes, 0 for none.
#[derive(Clone, Copy)]
struct Widths {
    /// The widest integer store.
    max: u64,
    /// A zero vector.
    zero_vector: u64,
    /// A vector constant that adjacent tiles repeat.
    pattern_vector: u64,
}

/// Merges of address-adjacent stores, widest first from the left.
fn plan<X>(
    cx: &RewriteContext<'_, X>,
    group: &[usize],
    run: &[Store],
    widths: Widths,
) -> Vec<Vec<usize>> {
    let mut plans = Vec::new();
    let candidates: Vec<u64> = [widths.pattern_vector, widths.zero_vector]
        .into_iter()
        .filter(|&width| width != 0)
        .chain(WIDTHS)
        .filter(|&width| {
            width
                <= widths
                    .max
                    .max(widths.zero_vector)
                    .max(widths.pattern_vector)
        })
        .collect();
    // Where the last pattern tile ended, in the group and in memory, and its bits.
    let mut previous_pattern: Option<(usize, BigInt, BigInt)> = None;
    let mut start = 0;
    while start < group.len() {
        let mut taken = 0;
        for &width in &candidates {
            let parts = tile(group, run, start, width);
            if parts.len() < 2 {
                continue;
            }
            if width == widths.pattern_vector {
                let bits = pattern_bits(parts, run);
                if bits.is_zero() {
                    continue;
                }
                let end = start + parts.len();
                let offset = &run[parts[0]].offset;
                let repeats = previous_pattern
                    .as_ref()
                    .is_some_and(|(at, address, pattern)| {
                        (*at, address, pattern) == (start, offset, &bits)
                    });
                if !repeats {
                    let following = tile(group, run, end, width);
                    if following.is_empty()
                        || run[following[0]].offset != offset + width
                        || pattern_bits(following, run) != bits
                        || !movable(cx, following, run)
                    {
                        continue;
                    }
                }
                if !movable(cx, parts, run) {
                    continue;
                }
                previous_pattern = Some((end, offset + width, bits));
            } else if (width > widths.max
                && parts
                    .iter()
                    .any(|&part| run[part].bits.as_ref().is_some_and(|bits| !bits.is_zero())))
                || !movable(cx, parts, run)
            {
                continue;
            }
            plans.push(parts.to_vec());
            taken = parts.len();
            break;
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
    let mut bits = combined_bits(parts, run);
    let value = if size > 8 {
        let ty = LlvmType::Vector {
            count: size / 8,
            scalable: false,
            element: Box::new(LlvmType::Integer(64)),
        };
        if bits.is_zero() {
            Const::Text(ty, "zeroinitializer".to_string())
        } else {
            let lanes: Vec<String> = (0..size / 8)
                .map(|lane| {
                    let word: BigInt = (&bits >> (64 * lane)) & BigInt::from(u64::MAX);
                    let word = u64::try_from(word).expect("64 bits");
                    format!("i64 {}", word as i64)
                })
                .collect();
            Const::Text(ty, format!("<{}>", lanes.join(", ")))
        }
    } else {
        if !(&bits >> (8 * size - 1)).is_zero() {
            bits -= BigInt::from(1) << (8 * size);
        }
        Const::Int(LlvmType::Integer(8 * size as u32), bits)
    };
    let state = input_state(cx.context, last);
    let stored = crate::isel::generic_build::build_constant(cx.context, cx.function, &value);
    let block = cx.block_of(last);
    let new = build_values(
        cx.context,
        block,
        GenericOp::Store,
        [Type::State],
        &[stored, address, state],
        crate::mir::generic::Store {
            align,
            ..crate::mir::generic::Store::new()
        },
    )[0];
    let old = state_result(cx.context, last);
    cx.context.replace_uses_with(old, Some(new));
    cx.context.invalidate_operation(last);
}

fn merge_run<X>(
    cx: &mut RewriteContext<'_, X>,
    operations: &[OperationId],
    widths: Widths,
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
        plans.extend(plan(cx, &group, &run, widths));
    }
    for parts in &plans {
        merge(cx, parts, &run);
    }
    !plans.is_empty()
}

/// Merge the constant stores of each run, preserving state order. `zero_vector_bytes` is the
/// size of a zero vector store that runs of zero bytes may merge into, beyond `max_bytes`,
/// `pattern_vector_bytes` that of a vector constant two or more adjacent tiles repeat.
pub fn merge_constant_stores<X>(
    cx: &mut RewriteContext<'_, X>,
    max_bytes: u32,
    zero_vector_bytes: u32,
    pattern_vector_bytes: u32,
) -> bool {
    if !cx.layout.little_endian() || max_bytes < 2 {
        return false;
    }
    let widths = Widths {
        max: u64::from(max_bytes),
        zero_vector: u64::from(zero_vector_bytes),
        pattern_vector: u64::from(pattern_vector_bytes),
    };
    let mut changed = false;
    for block in cx.blocks() {
        for run in runs(cx, block) {
            for window in run.chunks(MAX_RUN) {
                if window.len() > 1 {
                    changed |= merge_run(cx, window, widths);
                }
            }
        }
    }
    changed
}

/// The operation that makes a value, none for a block argument.
fn owner<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<OperationId> {
    matchers::defining_op(cx.context, value)
}

/// The ordinary load in the store's block whose value only `store` stores.
fn copied_load<X>(cx: &RewriteContext<'_, X>, store: OperationId) -> Option<OperationId> {
    let value = matchers::data_inputs(cx.context, store)[0];
    if cx.context.value(value).uses().len() != 1
        || !matchers::matches(cx.context, value, &[GenericOp::Load])
    {
        return None;
    }
    let load = owner(cx, value)?;
    (unordered_load(cx, load)
        && cx.context.operation(load).block == cx.context.operation(store).block)
        .then_some(load)
}

fn sole_user<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<OperationId> {
    let &[use_] = cx.context.value(value).uses() else {
        return None;
    };
    match cx.context.operand(use_).owner {
        OperandOwner::Operation(user) => Some(user),
        OperandOwner::Edge(_) => None,
    }
}

/// The size of a field type that copies as a vector lane: 4 or 8 bytes of an integer,
/// floating-point value or pointer.
fn copy_lane<X>(cx: &RewriteContext<'_, X>, ty: &LlvmType) -> Option<u64> {
    match ty {
        LlvmType::Integer(bits @ (32 | 64)) => Some(u64::from(*bits) / 8),
        LlvmType::Float | LlvmType::Double => {
            let t = ty.to_llvm()?;
            cx.layout.store_size(&t.types, t.get())
        }
        .ok(),
        LlvmType::Pointer { address_space }
            if matches!(cx.layout.pointer_size_bits(*address_space), Ok(32 | 64)) =>
        {
            {
                let t = ty.to_llvm()?;
                cx.layout.store_size(&t.types, t.get())
            }
            .ok()
        }
        _ => None,
    }
}

/// The state the copy's vector load reads at: the earlier load's input, if nothing but the two
/// loads and the first store lies between it and the second store, each state read by the next
/// alone. Loads first (forked from one state and joined, or chained) or interleaved, load,
/// store, load, store.
fn copy_start<X>(
    cx: &RewriteContext<'_, X>,
    first: OperationId,
    second: OperationId,
    loads: (OperationId, OperationId),
) -> Option<ValueId> {
    let c = &*cx.context;
    let input = |operation| input_state(c, operation);
    let output = |operation| state_result(c, operation);
    let user = |value| sole_user(cx, value);
    let (mut a, mut b) = loads;
    let before = input(first);
    let before_owner = owner(cx, before);
    if before_owner == Some(b) && user(output(b)) == Some(first) {
        (a, b) = (b, a);
    }
    if before_owner == Some(a)
        && user(output(a)) == Some(first)
        && owner(cx, input(a)) == Some(b)
        && user(output(b)) == Some(a)
        && user(output(first)) == Some(second)
    {
        // Chained loads: b, a, first, second.
        return Some(input(b));
    }
    let (mut a, mut b) = loads;
    if let Some(join) = before_owner
        && c.opcode(join) == GenericOp::StateJoin.id()
        && user(before) == Some(first)
        && c.operation(join).operands().len() == 2
        && {
            let owners: HashSet<Option<OperationId>> = c
                .operation(join)
                .operands()
                .iter()
                .map(|&operand| c.operand(operand).value.and_then(|value| owner(cx, value)))
                .collect();
            owners == HashSet::from_iter([Some(a), Some(b)])
        }
        && input(a) == input(b)
        && user(output(a)) == Some(join)
        && user(output(b)) == Some(join)
        && user(output(first)) == Some(second)
    {
        return Some(input(a));
    }
    if before_owner == Some(b) && user(output(b)) == Some(first) {
        (a, b) = (b, a);
    }
    if before_owner == Some(a)
        && user(output(a)) == Some(first)
        && input(b) == output(first)
        && user(output(first)) == Some(b)
        && input(second) == output(b)
        && user(output(b)) == Some(second)
    {
        // Interleaved: a, first, b, second. b moves above the first store.
        return Some(input(a));
    }
    None
}

fn alignment<X>(cx: &RewriteContext<'_, X>, access: OperationId) -> i64 {
    match matchers::generic(cx.context, access) {
        GenericProps::Load(record) => record.align,
        GenericProps::Store(record) => record.align,
        _ => unreachable!("a memory access"),
    }
}

/// Merge `second` and the store before it, each storing a load of the same field type, into
/// one copy of the two fields as a vector, if both the loads and the stores are adjacent in one
/// order.
fn merge_copy<X>(cx: &mut RewriteContext<'_, X>, second: OperationId, max_bytes: u64) -> bool {
    if !ordinary(cx, second) {
        return false;
    }
    let state = input_state(cx.context, second);
    let Some(mut first) = owner(cx, state) else {
        return false;
    };
    if !is_store(cx, first) {
        if cx.context.opcode(first) != GenericOp::Load.id() {
            return false;
        }
        let Some(before) = owner(cx, input_state(cx.context, first)) else {
            return false;
        };
        first = before;
    }
    if !is_store(cx, first)
        || cx.context.operation(first).block != cx.context.operation(second).block
        || !ordinary(cx, first)
    {
        return false;
    }
    let (Some(first_load), Some(second_load)) = (copied_load(cx, first), copied_load(cx, second))
    else {
        return false;
    };
    let loads = [first_load, second_load];
    let stores = [first, second];
    let ty = cx.value_type(cx.result(first_load));
    if cx.value_type(cx.result(second_load)) != ty {
        return false;
    }
    let Some(lane) = copy_lane(cx, &ty) else {
        return false;
    };
    if 2 * lane > max_bytes {
        return false;
    }
    let load_pointer =
        |cx: &RewriteContext<'_, X>, load| matchers::data_inputs(cx.context, load)[0];
    let (Some(source0), Some(source1), Some(target0), Some(target1)) = (
        memory_address(cx, load_pointer(cx, loads[0])),
        memory_address(cx, load_pointer(cx, loads[1])),
        memory_address(cx, pointer(cx, first)),
        memory_address(cx, pointer(cx, second)),
    ) else {
        return false;
    };
    let (sources, targets) = ([source0, source1], [target0, target1]);
    let distance = Some(BigInt::from(lane));
    let mut low = None;
    for index in [0, 1] {
        if address_difference(cx, &sources[index], &sources[1 - index]) == distance
            && address_difference(cx, &targets[index], &targets[1 - index]) == distance
        {
            low = Some(index);
        }
    }
    let Some(low) = low else {
        return false;
    };
    let Some(start) = copy_start(cx, first, second, (first_load, second_load)) else {
        return false;
    };
    if input_state(cx.context, second_load) == state_result(cx.context, first)
        && !accesses_disjoint(
            cx,
            pointer(cx, first),
            lane,
            load_pointer(cx, second_load),
            lane,
            Some((first, second_load)),
        )
    {
        // The second field is loaded after the first store, which may write it.
        return false;
    }
    let (source_load, target_store) = (loads[low], stores[low]);
    let vector_type = LlvmType::Vector {
        count: 2,
        scalable: false,
        element: Box::new(ty),
    };
    let join = owner(cx, input_state(cx.context, first));
    for operation in [first_load, second_load, first] {
        let output = state_result(cx.context, operation);
        let input = input_state(cx.context, operation);
        cx.context.replace_uses_with(output, Some(input));
    }
    let (source, source_align) = (load_pointer(cx, source_load), alignment(cx, source_load));
    let (target, target_align) = (pointer(cx, target_store), alignment(cx, target_store));
    let block = cx.block_of(second);
    let [value, copied] = build_values(
        cx.context,
        block,
        GenericOp::Load,
        [(&vector_type).result_type(), Type::State],
        &[source, start],
        Load {
            align: source_align,
            ..Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let new = build_values(
        cx.context,
        block,
        GenericOp::Store,
        [Type::State],
        &[value, target, copied],
        crate::mir::generic::Store {
            align: target_align,
            ..crate::mir::generic::Store::new()
        },
    )[0];
    let old = state_result(cx.context, second);
    cx.context.replace_uses_with(old, Some(new));
    for operation in [second, first, first_load, second_load] {
        cx.context.invalidate_operation(operation);
    }
    if let Some(join) = join
        && cx.context.is_live(join)
        && cx.context.opcode(join) == GenericOp::StateJoin.id()
        && cx
            .context
            .value(cx.context.operation(join).results()[0])
            .uses()
            .is_empty()
    {
        cx.context.invalidate_operation(join);
    }
    true
}

/// Copy two adjacent fields of one type, each loaded and stored on its own, as one vector of
/// `max_bytes` at most: a vector keeps each lane's poison apart, as the two copies did, where an
/// integer of both fields would be poison as a whole.
pub fn merge_field_copies<X>(cx: &mut RewriteContext<'_, X>, max_bytes: u32) -> bool {
    if max_bytes < 8 {
        return false;
    }
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if cx.context.is_live(operation)
                && is_store(cx, operation)
                && merge_copy(cx, operation, u64::from(max_bytes))
            {
                changed = true;
            }
        }
    }
    changed
}
