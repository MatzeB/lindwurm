"""Merge constant stores to adjacent bytes in unscheduled generic MIR.

Run after GEP/constant-expression expansion and before scalar legalization.
`merge_constant_stores()` takes the runs of stores of a block that follow one
another along exclusively used state edges, and merges the stores of
constants that tile adjacent bytes of one object, in address order, into
stores of 2, 4 or 8 bytes up to the target's `max_bytes`, a zero vector,
or repeated vector constants on local objects without visible reloads. The
merged store takes the place of the last of its stores in the run; every
store it moves past must be disjoint from the stores that move
(isel/memory_disambiguate.py, `accesses_disjoint()`). Constants are
integers, floating-point values, null pointers and zero vectors. Only little
endian layouts are supported. doc/load_store_combining.md has the design.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import dataclass
from itertools import pairwise

from ir.ir import Block, BlockEdgeOperand, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_values,
    function_of,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import LoadProperties, MemoryAccessProperties, StoreProperties
from isel.memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    DisambiguationPolicy,
    MemoryAddress,
    accesses_disjoint,
    address_difference,
    memory_address,
)
from isel.unread_loads import unordered_load
from llvm_ir.constant_pool import ConstantPool
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantPointerNull,
    ConstantVector,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mifunction import MIFunction
from mir.mistate import STATE_JOIN, input_state, state_result, type_state

# Stores of a run taken together, which bounds the pairs of stores checked.
_MAX_RUN = 64
# Widths of the merged integer stores, widest first.
_WIDTHS = (8, 4, 2)


def base_offset(pointer: Value, layout: DataLayout) -> tuple[Value, int]:
    """Split constant PtrAdd offsets where index arithmetic cannot wrap narrowly."""
    offset = 0
    typ = g.value_type(pointer)
    assert isinstance(typ, PointerType)
    # Adding offsets across a narrow index wrap needs further reasoning.
    if layout.index_size_bits(typ.address_space_id) != layout.pointer_size_bits(
        typ.address_space_id
    ):
        return pointer, 0
    while g.matches(pointer, I_PtrAdd):
        base, amount = g.data_inputs(g.operation(pointer))
        value = g.int_constant(amount)
        if value is None:
            break
        offset += value
        pointer = base
    return pointer, offset


@dataclass(slots=True)
class _Store:
    """A store of the run: its position, address and size, and for a
    constant, its bytes as a little-endian integer."""

    position: int
    operation: Operation
    size: int
    bits: int | None
    address: MemoryAddress | None
    offset: int = 0


def _ordinary(store: Operation) -> bool:
    access = store.props(MemoryAccessProperties)
    return not access.volatile and access.ordering is None


def _constant_bits(value: Value, size: int, layout: DataLayout) -> int | None:
    """The bytes of a constant stored in `size` bytes, if it fills them."""
    typ = g.value_type(value)
    try:
        if layout.size_in_bits(typ) != 8 * size:
            return None
    except LayoutError:
        return None
    mask = (1 << (8 * size)) - 1
    constant = g.int_constant(value)
    if constant is not None:
        return constant & mask
    bits = g.float_constant_bits(value)
    if bits is not None:
        return bits & mask
    payload = g.payload(value)
    if isinstance(payload, ConstantPointerNull) or (
        isinstance(payload, ConstantAggregateZero) and isinstance(typ, VectorType)
    ):
        return 0
    return None


def _store(
    position: int, store: Operation, layout: DataLayout, policy: DisambiguationPolicy
) -> _Store | None:
    value, pointer = g.data_inputs(store)
    try:
        size = layout.store_size(g.value_type(value))
    except LayoutError:
        return None
    bits = _constant_bits(value, size, layout)
    address = memory_address(pointer, layout, policy) if bits is not None else None
    return _Store(position, store, size, bits, address)


def _next_store(store: Operation) -> Operation | None:
    """The store of the block that alone reads the state `store` leaves."""
    uses = state_result(store).uses
    if len(uses) != 1 or not isinstance(uses[0], OpOperand):
        return None
    user = uses[0].owner
    if user.name is ops.I_Store and user.block is store.block and _ordinary(user):
        return user
    return None


def _runs(block: Block) -> list[list[Operation]]:
    """The block's runs of ordinary stores linked by exclusive state edges,
    in state order, of at least two stores."""
    linked: set[Operation] = set()
    for operation in block.operations:
        if operation.name is ops.I_Store and _ordinary(operation):
            following = _next_store(operation)
            if following is not None:
                linked.add(following)
    runs = []
    for operation in block.operations:
        if (
            operation.name is not ops.I_Store
            or not _ordinary(operation)
            or operation in linked
        ):
            continue
        run = [operation]
        while (following := _next_store(run[-1])) is not None:
            run.append(following)
        if len(run) > 1:
            runs.append(run)
    return runs


def _groups(constants: list[_Store]) -> list[list[_Store]]:
    """The constant stores by object, each in address order, without
    stores that overlap another one."""
    groups: list[list[_Store]] = []
    for store in constants:
        assert store.address is not None
        for group in groups:
            first = group[0].address
            assert first is not None
            distance = address_difference(first, store.address)
            if distance is not None:
                if distance >> (first.bits - 1):
                    distance -= 1 << first.bits
                store.offset = distance
                group.append(store)
                break
        else:
            groups.append([store])
    result = []
    for group in groups:
        group.sort(key=_offset)
        if all(a.offset + a.size <= b.offset for a, b in pairwise(group)):
            result.append(group)
    return result


def _offset(store: _Store) -> int:
    return store.offset


def _movable(
    merged: list[_Store],
    run: list[_Store],
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> bool:
    """Whether each store of `merged` may move down to the last of them: it
    is disjoint from every other store it passes."""
    last = max(store.position for store in merged)
    members = {store.position for store in merged}
    for store in merged:
        pointer = store.operation.operands[1].value
        access = store.operation.props(MemoryAccessProperties)
        for passed in run[store.position + 1 : last]:
            if passed.position in members:
                continue
            if not accesses_disjoint(
                pointer,
                store.size,
                passed.operation.operands[1].value,
                passed.size,
                layout,
                policy,
                access,
                passed.operation.props(MemoryAccessProperties),
            ):
                return False
    return True


def _tile(group: list[_Store], start: int, width: int) -> list[_Store]:
    """The stores at `start` that tile exactly `width` bytes, if any."""
    end, size = start, 0
    while end < len(group) and size < width:
        if (
            end > start
            and group[end].offset != group[end - 1].offset + group[end - 1].size
        ):
            return []
        size += group[end].size
        end += 1
    return group[start:end] if size == width else []


def _combined_bits(parts: list[_Store]) -> int:
    bits = 0
    for part in parts:
        assert part.bits is not None
        bits |= part.bits << (8 * (part.offset - parts[0].offset))
    return bits


def _has_local_reader(base: Value) -> bool:
    """Conservatively keep scalar stores when this function visibly reloads
    the local object. Follow address arithmetic and block arguments, but
    do not look into callees. Bound the pointer-use walk for large objects."""
    pending = [base]
    seen: set[Value] = set()
    budget = 512
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        for use in value.uses:
            budget -= 1
            if budget < 0:
                return True
            if isinstance(use, BlockEdgeOperand):
                pending.append(use.owner.dest.arguments[use.number])
            elif isinstance(use, OpOperand) and use.number == 0:
                if use.owner.name in (
                    ops.I_Load,
                    ops.I_AtomicRMW,
                    ops.I_AtomicCmpXchg,
                    ops.I_PtrToInt,
                ):
                    return True
                if use.owner.name is I_PtrAdd:
                    pending.append(use.owner.results[0])
    return False


def _pattern_width(first: _Store, width: int, readers: dict[Value, bool]) -> int:
    address = first.address
    assert address is not None
    if not width or address.terms or not g.matches(address.base, ops.I_Alloca):
        return 0
    base = address.base
    if base not in readers:
        readers[base] = _has_local_reader(base)
    return 0 if readers[base] else width


def _pattern_bits(parts: list[_Store]) -> int:
    # At least three scalar stores per vector to pay for its materialization.
    return (
        _combined_bits(parts)
        if len(parts) >= 3 and all(p.size <= 8 for p in parts)
        else 0
    )


def _plan(
    group: list[_Store],
    run: list[_Store],
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
    zero_vector_bytes: int,
    pattern_vector_bytes: int,
) -> list[list[_Store]]:
    """Merges of address-adjacent stores, widest first from the left."""
    plans: list[list[_Store]] = []
    start = 0
    previous_pattern: tuple[int, int, int] | None = None
    widths = tuple(
        width for width in (pattern_vector_bytes, zero_vector_bytes) if width
    )
    while start < len(group):
        taken = 0
        for width in (*widths, *_WIDTHS):
            if width > max(max_bytes, zero_vector_bytes, pattern_vector_bytes):
                continue
            parts = _tile(group, start, width)
            if len(parts) < 2:
                continue
            if width == pattern_vector_bytes:
                bits = _pattern_bits(parts)
                if not bits:
                    continue
                end = start + len(parts)
                if previous_pattern != (start, parts[0].offset, bits):
                    following = _tile(group, end, width)
                    if (
                        not following
                        or following[0].offset != parts[0].offset + width
                        or _pattern_bits(following) != bits
                        or not _movable(following, run, layout, policy)
                    ):
                        continue
                if not _movable(parts, run, layout, policy):
                    continue
                previous_pattern = (end, parts[0].offset + width, bits)
            elif (
                width > max_bytes and any(part.bits for part in parts)
            ) or not _movable(parts, run, layout, policy):
                continue
            plans.append(parts)
            taken = len(parts)
            break
        start += taken or 1
    return plans


def _merge(parts: list[_Store]) -> None:
    """Replace the last of `parts` by one store of all their bytes, and
    bypass the others."""
    last = max(parts, key=_position).operation
    first = parts[0].operation
    pointer = first.operands[1].value
    size = sum(part.size for part in parts)
    for part in parts:
        if part.operation is not last:
            replace_uses_with(state_result(part.operation), input_state(part.operation))
            invalidate_operation(part.operation)
    bits = _combined_bits(parts)
    function = function_of(last)
    if size > 8:
        lane = IntegerType(64)
        typ = VectorType(lane, size // 8)
        if not bits:
            constant = ConstantAggregateZero(typ)
        else:
            assert function.module is not None
            data = function.module.data
            pool = data.constants if data is not None else ConstantPool()
            constant = pool.aggregate(
                ConstantVector,
                typ,
                (pool.integer(lane, bits >> shift) for shift in range(0, 8 * size, 64)),
            )
        value = build_constant(function, constant)
    else:
        if bits >> (8 * size - 1):
            bits -= 1 << (8 * size)
        value = build_iconst(function, IntegerType(8 * size), bits)
    (outgoing,) = build_values(
        last.block,
        ops.I_Store,
        (type_state,),
        (value, pointer, input_state(last)),
        StoreProperties(align=first.props(MemoryAccessProperties).align),
    )
    replace_uses_with(state_result(last), outgoing)
    invalidate_operation(last)


def _position(store: _Store) -> int:
    return store.position


def _merge_run(
    operations: list[Operation],
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
    zero_vector_bytes: int,
    pattern_vector_bytes: int,
    readers: dict[Value, bool],
) -> bool:
    run = []
    for position, operation in enumerate(operations):
        store = _store(position, operation, layout, policy)
        if store is None:
            return False
        run.append(store)
    constants = [store for store in run if store.address is not None]
    plans = [
        plan
        for group in _groups(constants)
        for plan in _plan(
            group,
            run,
            layout,
            policy,
            max_bytes,
            zero_vector_bytes,
            _pattern_width(group[0], pattern_vector_bytes, readers)
            if len(group) >= 6
            else 0,
        )
    ]
    for plan in plans:
        _merge(plan)
    return bool(plans)


def merge_constant_stores(
    function: MIFunction,
    max_bytes: int,
    policy: DisambiguationPolicy = DEFAULT_DISAMBIGUATION,
    zero_vector_bytes: int = 0,
    pattern_vector_bytes: int = 0,
) -> bool:
    """Merge the constant stores of each run, preserving state order."""
    layout = function.data_layout
    if not layout.little_endian or max_bytes < 2:
        return False
    changed = False
    readers: dict[Value, bool] = {}
    for block in function:
        for run in _runs(block):
            for start in range(0, len(run), _MAX_RUN):
                window = run[start : start + _MAX_RUN]
                if len(window) > 1:
                    changed |= _merge_run(
                        window,
                        layout,
                        policy,
                        max_bytes,
                        zero_vector_bytes,
                        pattern_vector_bytes,
                        readers,
                    )
    return changed


def _copied_load(store: Operation) -> Operation | None:
    """The ordinary load in the store's block whose value only `store`
    stores."""
    value = g.data_inputs(store)[0]
    if len(value.uses) != 1 or not g.matches(value, ops.I_Load):
        return None
    load = g.operation(value)
    if not unordered_load(load) or load.block is not store.block:
        return None
    return load


def _sole_user(value: Value) -> Operation | None:
    uses = value.uses
    if len(uses) != 1 or not isinstance(uses[0], OpOperand):
        return None
    return uses[0].owner


def _copy_lane(typ: Type, layout: DataLayout) -> int | None:
    """The size of a field type that copies as a vector lane: 4 or 8 bytes
    of an integer, floating-point value or pointer."""
    if isinstance(typ, IntegerType) and typ.bits in (32, 64):
        return typ.bits // 8
    if typ in (typ_float, typ_double):
        return layout.store_size(typ)
    if isinstance(typ, PointerType) and layout.pointer_size_bits(
        typ.address_space_id
    ) in (32, 64):
        return layout.store_size(typ)
    return None


def _copy_start(
    first: Operation, second: Operation, loads: tuple[Operation, Operation]
) -> Value | None:
    """The state the copy's vector load reads at: the earlier load's input,
    if nothing but the two loads and the first store lies between it and
    the second store, each state read by the next alone. Loads first
    (forked from one state and joined, or chained) or interleaved, load,
    store, load, store."""
    a, b = loads
    before = input_state(first)
    if before.owner is b and _sole_user(state_result(b)) is first:
        a, b = b, a
    if (
        before.owner is a
        and _sole_user(state_result(a)) is first
        and input_state(a).owner is b
        and _sole_user(state_result(b)) is a
        and _sole_user(state_result(first)) is second
    ):
        # Chained loads: b, a, first, second.
        return input_state(b)
    a, b = loads
    owner = before.owner
    if (
        isinstance(owner, Operation)
        and owner.name is STATE_JOIN
        and _sole_user(before) is first
        and len(owner.operands) == 2
        and {operand.value.owner for operand in owner.operands} == {a, b}
        and input_state(a) is input_state(b)
        and _sole_user(state_result(a)) is owner
        and _sole_user(state_result(b)) is owner
        and _sole_user(state_result(first)) is second
    ):
        return input_state(a)
    if before.owner is b and _sole_user(state_result(b)) is first:
        a, b = b, a
    if (
        before.owner is a
        and _sole_user(state_result(a)) is first
        and input_state(b) is state_result(first)
        and _sole_user(state_result(first)) is b
        and input_state(second) is state_result(b)
        and _sole_user(state_result(b)) is second
    ):
        # Interleaved: a, first, b, second. b moves above the first store.
        return input_state(a)
    return None


def _merge_copy(
    second: Operation,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> bool:
    """Merge `second` and the store before it, each storing a load of the
    same field type, into one copy of the two fields as a vector, if both
    the loads and the stores are adjacent in one order."""
    block = second.block
    if not _ordinary(second):
        return False
    state = input_state(second)
    first = state.owner
    if first.name is not ops.I_Store:
        load = state.owner
        if not isinstance(load, Operation) or load.name is not ops.I_Load:
            return False
        first = input_state(load).owner
    if (
        not isinstance(first, Operation)
        or first.name is not ops.I_Store
        or first.block is not block
        or not _ordinary(first)
    ):
        return False
    first_load, second_load = _copied_load(first), _copied_load(second)
    if first_load is None or second_load is None:
        return False
    loads = first_load, second_load
    typ = g.value_type(loads[0].results[0])
    if g.value_type(loads[1].results[0]) != typ:
        return False
    lane = _copy_lane(typ, layout)
    if lane is None or 2 * lane > max_bytes:
        return False
    sources = [
        address
        for load in loads
        if (address := memory_address(load.operands[0].value, layout, policy))
    ]
    targets = [
        address
        for store in (first, second)
        if (address := memory_address(store.operands[1].value, layout, policy))
    ]
    if len(sources) != 2 or len(targets) != 2:
        return False
    low = None
    for index in (0, 1):
        source_low, source_high = sources[index], sources[1 - index]
        target_low, target_high = targets[index], targets[1 - index]
        if (
            address_difference(source_low, source_high) == lane
            and address_difference(target_low, target_high) == lane
        ):
            low = index
    if low is None:
        return False
    start = _copy_start(first, second, loads)
    if start is None:
        return False
    if input_state(second_load) is state_result(first) and not accesses_disjoint(
        first.operands[1].value,
        lane,
        second_load.operands[0].value,
        lane,
        layout,
        policy,
        first.props(MemoryAccessProperties),
        second_load.props(MemoryAccessProperties),
    ):
        # The second field is loaded after the first store, which may write it.
        return False
    source_load = loads[low]
    target_store = (first, second)[low]
    vector_type = VectorType(typ, 2)
    join = input_state(first).owner
    replaced = (*loads, first)
    for operation in replaced:
        replace_uses_with(state_result(operation), input_state(operation))
    copied, copied_state = build_values(
        block,
        ops.I_Load,
        (vector_type, type_state),
        (source_load.operands[0].value, start),
        LoadProperties(align=source_load.props(MemoryAccessProperties).align),
    )
    (outgoing,) = build_values(
        block,
        ops.I_Store,
        (type_state,),
        (copied, target_store.operands[1].value, copied_state),
        StoreProperties(align=target_store.props(MemoryAccessProperties).align),
    )
    replace_uses_with(state_result(second), outgoing)
    for operation in (second, first, *loads):
        invalidate_operation(operation)
    if (
        isinstance(join, Operation)
        and join.name is STATE_JOIN
        and not join.results[0].uses
    ):
        invalidate_operation(join)
    return True


def merge_field_copies(
    function: MIFunction,
    max_bytes: int,
    policy: DisambiguationPolicy = DEFAULT_DISAMBIGUATION,
) -> bool:
    """Copy two adjacent fields of one type, each loaded and stored on its
    own, as one vector of `max_bytes` at most: a vector keeps each lane's
    poison apart, as the two copies did, where an integer of both fields
    would be poison as a whole (doc/load_store_combining.md)."""
    layout = function.data_layout
    if max_bytes < 8:
        return False
    changed = False
    for block in function:
        for operation in tuple(block.operations):
            if (
                operation.name is ops.I_Store
                and operation.block is block
                and _merge_copy(operation, layout, policy, max_bytes)
            ):
                changed = True
    return changed
