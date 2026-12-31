//! Recover exact contiguous loads from integer byte reconstruction (Python's
//! `isel/loaded_bytes.py`).
//!
//! Run before vector type legalization, after masked accesses have expanded. Follow bytes
//! through constant shuffles, inserts, zero extensions, byte shifts and ORs, including OR
//! reductions. A complete native-order tiling becomes one load of the result type, within the
//! target's unaligned size limit. No byte outside the original ordinary loads is read. All
//! source bytes must be unchanged at the latest source load's input state; its outgoing
//! observers also wait for the replacement read. Earlier observers must precede that frontier or
//! wait for its outgoing state. Shared computations remain valid. The load combine rejects unknown
//! bytes, holes and permutations. For [`byte_columns`] the same query stops at a byte vector,
//! allowing permutations and zeroes without moving a load.
//!
//! [`masked_load_tiling`] asks, before masked accesses expand, whether the active lanes of a masked
//! load with a constant mask would complete such a tiling once they are loads, so that the target
//! can keep them scalar for this combine rather than widen the access.
use super::masked_memory::constant_masked_load;
use super::memory_disambiguate::{
    address_difference, load_unchanged_at, memory_address, unordered_load,
};
use super::rewrite::RewriteContext;
use super::rewrite::builder::replace_pure;
use super::rewrite::matchers::{self, IntLane};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::generic::GenericProps;
use crate::mir::generic::Plain;
use crate::mir::state::{input_state, join_states, state_result};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use num_traits::ToPrimitive;

/// A known zero byte, or a source value and its byte offset.
type Byte = Option<(ValueId, usize)>;
/// The bytes of a value from its least significant; none for an unknown value.
type Bytes = Option<Vec<Byte>>;

/// The lanes of an integer value and the bytes of each.
fn shape<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<(usize, usize)> {
    if cx.context.value(value).ty == Type::State {
        return None;
    }
    let mut ty = cx.value_type(value);
    let mut lanes = 1;
    if let LlvmType::Vector {
        count,
        scalable,
        element,
    } = ty
    {
        if scalable || count > 64 {
            return None;
        }
        lanes = count as usize;
        ty = *element;
    }
    match ty {
        LlvmType::Integer(bits @ (8 | 16 | 32 | 64)) => Some((lanes, bits as usize / 8)),
        _ => None,
    }
}

/// The constant in a lane of an integer constant, modulo its width.
fn constant<X>(cx: &RewriteContext<'_, X>, value: ValueId, lane: usize) -> Option<u128> {
    let lanes = matchers::int_lanes(cx.context, value)?;
    let lane = if lanes.len() == 1 && matchers::int_constant(cx.context, value).is_some() {
        lanes[0]
    } else {
        *lanes.get(lane)?
    };
    match lane {
        IntLane::Value(value) => Some(value),
        _ => None,
    }
}

fn merge(first: Bytes, second: Bytes) -> Bytes {
    let (first, second) = (first?, second?);
    if first.len() != second.len() {
        return None;
    }
    let mut result = Vec::with_capacity(first.len());
    for (a, b) in first.into_iter().zip(second) {
        if a.is_some() && b.is_some() && a != b {
            return None;
        }
        result.push(a.or(b));
    }
    Some(result)
}

struct Trace<'a> {
    source_type: Option<&'a LlvmType>,
    /// Also read the active lanes of masked loads with constant masks.
    masked: bool,
    /// Cache insertion order for byte columns. Load combining never fills this.
    order: Vec<ValueId>,
    block: Option<BlockId>,
    remaining: i64,
    depth: usize,
    cache: HashMap<(ValueId, i128), Bytes>,
}

impl<'a> Trace<'a> {
    fn new(block: Option<BlockId>, source_type: Option<&'a LlvmType>) -> Self {
        Self {
            block,
            source_type,
            masked: false,
            order: Vec::new(),
            remaining: 512,
            depth: 0,
            cache: HashMap::default(),
        }
    }

    fn lane<X>(&mut self, cx: &RewriteContext<'_, X>, value: ValueId, lane: i128) -> Bytes {
        let key = (value, lane);
        if let Some(known) = self.cache.get(&key) {
            return known.clone();
        }
        self.remaining -= 1;
        let (lanes, size) = shape(cx, value)?;
        if self.remaining < 0 || self.depth >= 64 || lane < 0 || lane >= lanes as i128 {
            return None;
        }
        self.cache.insert(key, None);
        if self.source_type.is_some() {
            self.order.push(value);
        }
        self.depth += 1;
        let result = self.trace(cx, value, lane as usize, lanes, size);
        self.depth -= 1;
        self.cache.insert(key, result.clone());
        result
    }

    fn trace<X>(
        &mut self,
        cx: &RewriteContext<'_, X>,
        value: ValueId,
        lane: usize,
        lanes: usize,
        size: usize,
    ) -> Bytes {
        if constant(cx, value, lane) == Some(0) {
            return Some(vec![None; size]);
        }
        if self
            .source_type
            .is_some_and(|ty| cx.value_type(value) == *ty)
        {
            return (!matchers::is_undef_or_poison(cx.context, value))
                .then(|| vec![Some((value, lane))]);
        }
        let operation = matchers::defining_op(cx.context, value)?;
        if cx.context.operation(operation).block != self.block {
            return None;
        }
        if self.source_type.is_none() && unordered_load(cx, operation) {
            return Some(
                (0..size)
                    .map(|byte| Some((value, lane * size + byte)))
                    .collect(),
            );
        }
        if self.source_type.is_none()
            && self.masked
            && let Some((_, active)) = constant_masked_load(cx, operation)
        {
            return active[lane].then(|| {
                (0..size)
                    .map(|byte| Some((value, lane * size + byte)))
                    .collect()
            });
        }
        let is = |op: GenericOp| cx.context.opcode(operation) == op.id();
        let inputs = matchers::data_inputs(cx.context, operation);
        let lane_number = lane as i128;
        if is(GenericOp::Or) {
            let first = self.lane(cx, inputs[0], lane_number);
            let second = self.lane(cx, inputs[1], lane_number);
            return merge(first, second);
        }
        if is(GenericOp::Zext) || is(GenericOp::Trunc) {
            let mut source = self.lane(cx, cx.input(value, 0), lane_number)?;
            source.resize(size, None);
            return Some(source);
        }
        if is(GenericOp::Shl) {
            let shift = constant(cx, inputs[1], lane)?;
            if shift >= 8 * size as u128 || shift % 8 != 0 {
                return None;
            }
            let data = self.lane(cx, inputs[0], lane_number)?;
            let mut result = vec![None; shift as usize / 8];
            result.extend(data);
            result.truncate(size);
            return Some(result);
        }
        if is(GenericOp::ShuffleVector) {
            let mask = matchers::vector_mask(cx.context, value)?;
            let index = (*mask.get(lane)?)?;
            let LlvmType::Vector { count, .. } = cx.value_type(inputs[0]) else {
                unreachable!("a shuffle of vectors");
            };
            let count = count as usize;
            let source = if index < count { inputs[0] } else { inputs[1] };
            return self.lane(cx, source, (index % count) as i128);
        }
        if is(GenericOp::InsertElement) {
            let number = matchers::int_constant(cx.context, inputs[2])?.to_i128()?;
            if number < 0 || number >= lanes as i128 {
                return None;
            }
            return if number == lane_number {
                self.lane(cx, inputs[1], 0)
            } else {
                self.lane(cx, inputs[0], lane_number)
            };
        }
        if is(GenericOp::ExtractElement) {
            let number = matchers::int_constant(cx.context, inputs[1])?;
            // A lane beyond every vector is no lane.
            let number = number.to_i128().unwrap_or(-1);
            return self.lane(cx, inputs[0], number);
        }
        None
    }
}

/// Trace a vector OR to a single byte vector. A mask entry of -1 supplies zero.
/// Retire intermediates in first-visit order, parents before children.
pub(crate) fn byte_columns<X>(
    cx: &RewriteContext<'_, X>,
    root: OperationId,
    source_type: &LlvmType,
) -> Option<(ValueId, Vec<OperationId>, Vec<i32>)> {
    debug_assert!(
        matches!(source_type, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(8))
    );
    let mut trace = Trace::new(cx.context.operation(root).block, Some(source_type));
    let result = cx.result(root);
    let LlvmType::Vector { count, .. } = cx.value_type(result) else {
        unreachable!("a vector OR")
    };
    let mut source = None;
    let mut mask = Vec::new();
    for lane in 0..count {
        for byte in trace.lane(cx, result, i128::from(lane))? {
            let Some((value, offset)) = byte else {
                mask.push(-1);
                continue;
            };
            if source.is_some_and(|s| s != value) {
                return None;
            }
            source = Some(value);
            mask.push(offset as i32);
        }
    }
    let source = source?;
    let mut seen = HashSet::default();
    let mut chain = Vec::new();
    for value in trace.order {
        // Shifts and truncations may discard every byte of a second input.
        // Every value where tracing stopped is outside the tree.
        if !seen.insert(value)
            || cx.value_type(value) == *source_type
            || matchers::matches(cx.context, value, &[GenericOp::Constant, GenericOp::Iconst])
        {
            continue;
        }
        if value != result && cx.context.value(value).uses().len() != 1 {
            return None;
        }
        chain.push(matchers::defining_op(cx.context, value).expect("a traced intermediate"));
    }
    Some((source, chain, mask))
}

/// The bytes of the operation's result, where it is a vector OR or an OR reduction; `masked` as in
/// [`Trace`].
fn bytes<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
    max_bytes: usize,
    masked: bool,
) -> Bytes {
    let &result = cx.context.operation(operation).results().first()?;
    let (lanes, size) = shape(cx, result)?;
    let mut trace = Trace::new(cx.context.operation(operation).block, None);
    trace.masked = masked;
    let ty = cx.value_type(result);
    let vector = matches!(ty, LlvmType::Vector { .. });
    if cx.context.opcode(operation) == GenericOp::Or.id() && vector {
        if size < 2 || lanes * size > max_bytes {
            return None;
        }
        let mut all = Vec::new();
        let mut complete = true;
        for lane in 0..lanes {
            match trace.lane(cx, result, lane as i128) {
                Some(part) => all.extend(part),
                None => complete = false,
            }
        }
        return complete.then_some(all);
    }
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() || vector {
        return None;
    }
    let name = &matchers::builtin_record(cx.context, operation)?.callee_name;
    if !name.starts_with("llvm.vector.reduce.or.") || size > max_bytes {
        return None;
    }
    let &[source] = matchers::call_arguments(cx.context, operation).as_slice() else {
        return None;
    };
    let (source_lanes, source_size) = shape(cx, source)?;
    if source_size != size {
        return None;
    }
    let mut merged: Bytes = Some(vec![None; size]);
    for lane in 0..source_lanes {
        merged = merge(merged, trace.lane(cx, source, lane as i128));
        if merged.is_none() {
            break;
        }
    }
    merged
}

fn pointer<X>(cx: &RewriteContext<'_, X>, load: OperationId) -> ValueId {
    matchers::data_inputs(cx.context, load)[0]
}

/// The loads of the bytes and the offset in each; none where a byte is a known zero.
fn loaded_bytes<X>(
    cx: &RewriteContext<'_, X>,
    sources: Vec<Byte>,
) -> Option<Vec<(OperationId, usize)>> {
    sources
        .into_iter()
        .map(|byte| {
            let (value, offset) = byte?;
            Some((
                matchers::defining_op(cx.context, value).expect("a loaded byte"),
                offset,
            ))
        })
        .collect()
}

/// Whether the bytes, in order, are those of consecutive addresses, all read in `block`.
fn contiguous<X>(
    cx: &RewriteContext<'_, X>,
    loaded: &[(OperationId, usize)],
    block: Option<BlockId>,
    masked: bool,
) -> bool {
    let address = |load: OperationId| {
        let pointer = if cx.context.opcode(load) == GenericOp::Load.id() {
            pointer(cx, load)
        } else if masked {
            constant_masked_load(cx, load)?.0
        } else {
            return None;
        };
        memory_address(cx, pointer)
    };
    let (first, offset) = loaded[0];
    let Some(start) = address(first) else {
        return false;
    };
    loaded.iter().enumerate().all(|(number, &(load, byte))| {
        cx.context.operation(load).block == block
            && address(load)
                .and_then(|address| address_difference(cx, &start, &address))
                .is_some_and(|distance| {
                    distance + BigInt::from(byte) == BigInt::from(offset + number)
                })
    })
}

/// The size of the largest complete tiling, as [`combine_loaded_bytes`] replaces one, that reads
/// the active lanes of `call`, a masked load with a constant mask, together with ordinary loads and
/// other such masked loads of its block; 0 for none. The combine sees the tiling once the masked
/// loads are expanded into loads of their lanes; only it proves that the bytes are unchanged.
pub(crate) fn masked_load_tiling<X>(
    cx: &RewriteContext<'_, X>,
    call: OperationId,
    max_bytes: usize,
) -> usize {
    /// The operations through which to look for the OR or OR reduction that combines bytes.
    const STEPS: [GenericOp; 7] = [
        GenericOp::Or,
        GenericOp::Zext,
        GenericOp::Trunc,
        GenericOp::Shl,
        GenericOp::ShuffleVector,
        GenericOp::InsertElement,
        GenericOp::ExtractElement,
    ];
    if !cx.layout.little_endian() || constant_masked_load(cx, call).is_none() {
        return 0;
    }
    let block = cx.context.operation(call).block;
    let loaded_value = cx.result(call);
    let mut pending = vec![loaded_value];
    let mut seen: HashSet<OperationId> = HashSet::default();
    let mut best = 0;
    while seen.len() < 64
        && let Some(value) = pending.pop()
    {
        for &use_ in cx.context.value(value).uses() {
            let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
                continue;
            };
            if cx.context.operation(user).block != block || !seen.insert(user) {
                continue;
            }
            let opcode = cx.context.opcode(user);
            let reduction = opcode == GenericOp::BuiltinCall.id()
                && matchers::builtin_record(cx.context, user)
                    .is_some_and(|record| record.callee_name.starts_with("llvm.vector.reduce.or."));
            if !reduction && !STEPS.iter().any(|step| step.id() == opcode) {
                continue;
            }
            if (reduction || opcode == GenericOp::Or.id())
                && let Some(sources) = bytes(cx, user, max_bytes, true)
                && sources.len() > best
                && sources.iter().flatten().any(|byte| byte.0 == loaded_value)
                && let Some(loaded) = loaded_bytes(cx, sources)
                && contiguous(cx, &loaded, block, true)
            {
                best = loaded.len();
            }
            if !reduction {
                pending.push(cx.result(user));
            }
        }
    }
    best
}

fn gcd(mut a: u64, mut b: u64) -> u64 {
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a
}

fn combine<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId, max_bytes: usize) -> bool {
    let Some(sources) = bytes(cx, operation, max_bytes, false) else {
        return false;
    };
    let Some(loaded) = loaded_bytes(cx, sources) else {
        return false;
    };
    let Some(&(first, offset)) = loaded.first() else {
        return false;
    };
    if !contiguous(cx, &loaded, cx.context.operation(operation).block, false) {
        return false;
    }
    let loads: HashSet<OperationId> = loaded.iter().map(|&(load, _)| load).collect();
    let Some(last) = last_reader(cx, &loaded, &loads) else {
        return false;
    };
    let state = input_state(cx.context, last);
    let mut address = pointer(cx, first);
    // Do not introduce a dependency cycle through an address computed by one of the reads whose
    // outgoing observations are being joined.
    let block = cx.context.operation(operation).block;
    let mut pending = vec![address];
    let mut seen = HashSet::default();
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        if seen.len() > 64 {
            return false;
        }
        let Some(owner) = matchers::defining_op(cx.context, value) else {
            continue;
        };
        if loads.contains(&owner) {
            return false;
        }
        if cx.context.operation(owner).block == block {
            pending.extend(
                cx.context
                    .operation(owner)
                    .operands()
                    .iter()
                    .filter_map(|&operand| cx.context.operand(operand).value),
            );
        }
    }
    let ty = cx.value_type(cx.result(operation));
    if offset != 0 {
        let pointer_type = cx.value_type(address);
        let LlvmType::Pointer { address_space } = pointer_type else {
            unreachable!("a load from a pointer");
        };
        let bits = cx
            .layout
            .index_size_bits(address_space)
            .expect("an index width") as u32;
        let offset = crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(bits),
            offset,
        );
        let moved = cx.build_value(
            cx.block_of(operation),
            GenericOp::PtrAdd,
            &pointer_type,
            &[address, offset],
            Plain,
        );
        address = moved;
    }
    let original = state_result(cx.context, last);
    let users = cx.context.value(original).uses().to_vec();
    let align = match matchers::generic(cx.context, first) {
        GenericProps::Load(record) if record.align != 0 => record.align,
        _ => 1,
    };
    let at = cx.block_of(operation);
    let [replacement_value, output] = crate::isel::generic_build::build_values(
        cx.context,
        at,
        crate::mir::GenericOp::Load,
        [
            crate::isel::generic_build::ResultType::result_type(&ty),
            crate::mir::Type::State,
        ],
        &[address, state],
        crate::mir::generic::Load {
            align: gcd(align as u64, offset as u64) as i64,
            ..crate::mir::generic::Load::new()
        },
    )[..] else {
        unreachable!("a load's value and state")
    };
    let joined = join_states(
        cx.context,
        block.expect("a placed operation"),
        &[original, output],
        None,
    );
    for user in users {
        cx.context.set_operand(user, Some(joined));
    }
    replace_pure(cx.context, operation, replacement_value);
    true
}

/// The state inputs of an operation.
fn state_inputs<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> Vec<ValueId> {
    cx.context
        .operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.context.operand(operand).value)
        .filter(|&value| cx.context.value(value).ty == Type::State)
        .collect()
}

/// The states that `values` follow within `block`, themselves included; none beyond `budget`.
fn state_ancestors<X>(
    cx: &RewriteContext<'_, X>,
    values: &[ValueId],
    block: Option<BlockId>,
    budget: i64,
) -> Option<HashSet<ValueId>> {
    let mut pending = values.to_vec();
    let mut seen = HashSet::default();
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        if seen.len() as i64 > budget {
            return None;
        }
        if let Some(owner) = matchers::defining_op(cx.context, value)
            && cx.context.operation(owner).block == block
        {
            pending.extend(state_inputs(cx, owner));
        }
    }
    Some(seen)
}

/// The load of `loads` at whose state one read can replace them all: one that the state graph
/// orders behind the others, at which each of them would read the same bytes, and whose output
/// their observers wait for. Loads of one state all qualify by order; the one of the highest
/// byte is tried first (Python `_last_reader`).
fn last_reader<X>(
    cx: &RewriteContext<'_, X>,
    loaded: &[(OperationId, usize)],
    loads: &HashSet<OperationId>,
) -> Option<OperationId> {
    let budget = cx.disambiguation.move_work;
    let mut tried: HashSet<OperationId> = HashSet::default();
    for &(candidate, _) in loaded.iter().rev() {
        if !tried.insert(candidate) {
            continue;
        }
        let state = input_state(cx.context, candidate);
        let block = cx.context.operation(candidate).block;
        let before = state_ancestors(cx, &[state], block, budget)?;
        if loads
            .iter()
            .all(|&load| before.contains(&input_state(cx.context, load)))
            && loads.iter().all(|&load| load_unchanged_at(cx, load, state))
            && observers_ordered(cx, loads, candidate, &before, budget)
        {
            return Some(candidate);
        }
    }
    None
}

/// `last` reads behind the other loads, whose states `before` holds with their ancestors.
/// Earlier readers' observers must either precede that frontier (the contents proof covers
/// intervening writes) or wait for the last reader's output, whose observers will also wait for
/// the replacement read.
fn observers_ordered<X>(
    cx: &RewriteContext<'_, X>,
    loads: &HashSet<OperationId>,
    last: OperationId,
    before: &HashSet<ValueId>,
    budget: i64,
) -> bool {
    let block = cx.context.operation(last).block;
    let predecessors: HashSet<OperationId> = before
        .iter()
        .filter_map(|&value| matchers::defining_op(cx.context, value))
        .collect();
    let output = state_result(cx.context, last);
    let mut remaining = budget;
    for &load in loads {
        if load == last {
            continue;
        }
        for &use_ in cx.context.value(state_result(cx.context, load)).uses() {
            remaining -= 1;
            if remaining < 0 {
                return false;
            }
            let OperandOwner::Operation(owner) = cx.context.operand(use_).owner else {
                return false;
            };
            if owner == last || predecessors.contains(&owner) {
                continue;
            }
            if cx.context.operation(owner).block != block {
                return false;
            }
            let inputs = state_inputs(cx, owner);
            match state_ancestors(cx, &inputs, block, budget) {
                Some(ancestors) if ancestors.contains(&output) => {}
                _ => return false,
            }
        }
    }
    true
}

/// Replace complete byte tilings; the target authorizes unaligned reads of `max_bytes`.
pub fn combine_loaded_bytes<X>(cx: &mut RewriteContext<'_, X>, max_bytes: usize) -> bool {
    if !cx.layout.little_endian() || max_bytes < 2 {
        return false;
    }
    let mut changed = false;
    for block in cx.blocks() {
        let operations = cx.context.block(block).operations().to_vec();
        for &operation in operations.iter().rev() {
            let opcode = cx.context.opcode(operation);
            if opcode == GenericOp::Or.id() || opcode == GenericOp::BuiltinCall.id() {
                changed |= combine(cx, operation, max_bytes);
            }
        }
    }
    if changed {
        // Retire dead reconstruction before legalization expands its vectors.
        super::unread_loads::remove_unread_loads(cx.context, cx.function);
    }
    changed
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::isel::generic_build::build_splat;
    use crate::mir::{MIFunction, OperationProperties, new_context};

    #[test]
    fn cache_hits_keep_their_place_and_refused_queries_spend_budget_without_an_entry() {
        let mut context = new_context();
        let function = MIFunction::new(&mut context, "order");
        let block = context.add_block(function.body, "entry", Default::default());
        let input = context.add_argument(block, Type::Llvm("<2 x i8>".into()));
        let op = context.add_operation(block, GenericOp::Zext.id(), OperationProperties::default());
        context.add_operand(OperandOwner::Operation(op), Some(input));
        let result = context.add_result(op, Type::Llvm("<2 x i16>".into()));
        let mut data = None;
        let cx = RewriteContext::new(&mut context, &function, &mut data, ());
        let bytes = cx.value_type(input);
        let mut trace = Trace::new(Some(block), Some(&bytes));
        trace.remaining = 4;
        assert_eq!(
            trace.lane(&cx, result, 0),
            Some(vec![Some((input, 0)), None])
        );
        assert_eq!(trace.order, [result, input]);
        assert!(trace.lane(&cx, input, 2).is_none());
        trace.depth = 64;
        assert!(trace.lane(&cx, input, 1).is_none());
        trace.depth = 0;
        assert_eq!(trace.remaining, 0);
        assert!(trace.lane(&cx, result, 1).is_none());
        assert!(trace.lane(&cx, result, 0).is_some());
        assert_eq!(trace.remaining, -1);
        assert_eq!(trace.order, [result, input]);
    }

    #[test]
    fn discarded_byte_sources_are_never_retired_with_the_or_tree() {
        for computed in [false, true] {
            let mut context = new_context();
            let function = MIFunction::new(&mut context, "columns");
            let block = context.add_block(function.body, "entry", Default::default());
            let bytes = Type::Llvm("<2 x i8>".into());
            let words = Type::Llvm("<2 x i16>".into());
            let a = context.add_argument(block, bytes.clone());
            let b = context.add_argument(block, bytes.clone());
            let shift = build_splat(
                &mut context,
                &function,
                &LlvmType::from_mir_text("<2 x i16>"),
                8,
            );
            let mut build = |kind: GenericOp, ty: &Type, inputs: &[ValueId]| {
                let op = context.add_operation(block, kind.id(), OperationProperties::default());
                for &v in inputs {
                    context.add_operand(OperandOwner::Operation(op), Some(v));
                }
                (op, context.add_result(op, ty.clone()))
            };
            let b = if computed {
                build(GenericOp::Mul, &bytes, &[b, b]).1
            } else {
                b
            };
            let (lo, x) = build(GenericOp::Zext, &words, &[a]);
            let (hi, y) = build(GenericOp::Zext, &words, &[b]);
            let (left, z) = build(GenericOp::Shl, &words, &[y, shift]);
            let (inner, w) = build(GenericOp::Or, &words, &[x, z]);
            let (outer, u) = build(GenericOp::Shl, &words, &[w, shift]);
            let (other, v) = build(GenericOp::Zext, &words, &[a]);
            let (root, _) = build(GenericOp::Or, &words, &[u, v]);
            let mut data = None;
            let cx = RewriteContext::new(&mut context, &function, &mut data, ());
            let (source, chain, mask) = byte_columns(&cx, root, &cx.value_type(a)).unwrap();
            assert_eq!(source, a);
            assert_eq!(chain, [root, outer, inner, lo, left, hi, other]);
            assert_eq!(mask, [0, 0, 1, 1]);
        }
    }
}
