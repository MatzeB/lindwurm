"""Merge constant stores to adjacent bytes in unscheduled generic MIR.

Run after GEP/constant-expression expansion and before scalar legalization.
`merge_constant_stores()` takes the runs of stores of a block that follow one
another along exclusively used state edges, and merges the stores of
constants that tile adjacent bytes of one object, in address order, into
stores of 2, 4 or 8 bytes up to the target's `max_bytes`, or into one store
of a zero vector of `zero_vector_bytes` where the target allows it. The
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

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    DisambiguationPolicy,
    MemoryAddress,
    accesses_disjoint,
    address_difference,
    memory_address,
)
from isel.rewrite_utils import emit
from llvm_ir.constants import (
    ConstantAggregateZero,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_void
from mir.mifunction import MIFunction
from mir.mistate import input_state, state_result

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
    while g.matches(pointer, ops.I_PtrAdd):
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


def _plan(
    group: list[_Store],
    run: list[_Store],
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
    zero_vector_bytes: int,
) -> list[list[_Store]]:
    """Merges of address-adjacent stores, widest first from the left."""
    plans: list[list[_Store]] = []
    start = 0
    while start < len(group):
        taken = 0
        widths = (zero_vector_bytes, *_WIDTHS) if zero_vector_bytes else _WIDTHS
        for width in widths:
            if width > max(max_bytes, zero_vector_bytes):
                continue
            end, size = start, 0
            while end < len(group) and size < width:
                if (
                    end > start
                    and group[end].offset != group[end - 1].offset + group[end - 1].size
                ):
                    break
                size += group[end].size
                end += 1
            parts = group[start:end]
            if size != width or len(parts) < 2:
                continue
            if width > max_bytes and any(part.bits for part in parts):
                continue
            if _movable(parts, run, layout, policy):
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
    if size > 8:
        value = ConstantAggregateZero(VectorType(IntegerType(64), size // 8))
    else:
        bits = 0
        for part in parts:
            assert part.bits is not None
            bits |= part.bits << (8 * (part.offset - parts[0].offset))
        if bits >> (8 * size - 1):
            bits -= 1 << (8 * size)
        value = ConstantInt(IntegerType(8 * size), bits)
    merged = emit(
        last.block,
        ops.I_Store,
        typ_void,
        (value, pointer),
        state=input_state(last),
        before=last,
        align=first.props(MemoryAccessProperties).align,
    )
    replace_uses_with(state_result(last), state_result(merged))
    invalidate_operation(last)


def _position(store: _Store) -> int:
    return store.position


def _merge_run(
    operations: list[Operation],
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
    zero_vector_bytes: int,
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
        for plan in _plan(group, run, layout, policy, max_bytes, zero_vector_bytes)
    ]
    for plan in plans:
        _merge(plan)
    return bool(plans)


def merge_constant_stores(
    function: MIFunction,
    max_bytes: int,
    policy: DisambiguationPolicy = DEFAULT_DISAMBIGUATION,
    zero_vector_bytes: int = 0,
) -> bool:
    """Merge the constant stores of each run, preserving state order."""
    layout = function.data_layout
    if not layout.little_endian or max_bytes < 2:
        return False
    changed = False
    for block in function:
        for run in _runs(block):
            for start in range(0, len(run), _MAX_RUN):
                window = run[start : start + _MAX_RUN]
                if len(window) > 1:
                    changed |= _merge_run(
                        window, layout, policy, max_bytes, zero_vector_bytes
                    )
    return changed
