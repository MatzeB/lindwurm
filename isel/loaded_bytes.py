"""Recover exact contiguous loads from integer byte reconstruction.

Run before vector type legalization, after masked accesses have expanded.
Follow bytes through constant shuffles, inserts, zero extensions,
byte shifts and ORs, including OR reductions. A complete native-order tiling
becomes one load of the result type, within the target's unaligned size limit.
No byte outside the original ordinary loads is read. All source bytes must
be unchanged at the latest source load's input state; its outgoing observers
also wait for the replacement read. Earlier observers must precede that
frontier or wait for its outgoing state. Shared computations remain valid.
The load combine rejects unknown bytes, holes and permutations. The same
bounded query, stopped at a byte vector, gives byte_columns() the mask
for a pure permutation with optional zero bytes. It never moves a load.

`masked_load_tiling()` asks, before masked accesses expand, whether the
active lanes of a masked load with a constant mask would complete such a
tiling once they are loads, so that the target can keep them scalar for
this combine rather than widen the access.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from math import gcd

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, build_values, function_of
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties, LoadProperties
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    address_difference,
    load_unchanged_at,
    memory_address,
)
from isel.rewrite_utils import replace_pure
from isel.unread_loads import remove_unread_loads, unordered_load
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, join_states, state_result, type_state

# None inside a byte sequence means known zero; None for the whole query
# means unknown. A nonzero source names a value and its byte offset.
type Byte = tuple[Value, int] | None
type Bytes = tuple[Byte, ...]
# The pointer and active lanes of a masked load with a constant mask, None
# for any other operation.
type MaskedLanes = Callable[[Operation], tuple[Value, tuple[bool, ...]] | None]


def _shape(value: Value) -> tuple[int, int] | None:
    typ = g.value_type(value)
    lanes = 1
    if isinstance(typ, VectorType):
        if typ.scalable or typ.num_elements > 64:
            return None
        lanes, typ = typ.num_elements, typ.element_type
    if not isinstance(typ, IntegerType) or typ.bits not in (8, 16, 32, 64):
        return None
    return lanes, typ.bits // 8


def _constant(value: Value, lane: int) -> int | None:
    scalar = g.int_constant(value)
    if scalar is not None:
        return scalar
    constant = g.payload(value)
    if isinstance(constant, ConstantAggregateZero):
        return 0
    if isinstance(constant, ConstantVector):
        element = constant.operands[lane]
        if isinstance(element, ConstantInt):
            return element.value
    return None


def _merge(first: Bytes | None, second: Bytes | None) -> Bytes | None:
    if first is None or second is None or len(first) != len(second):
        return None
    result: list[Byte] = []
    for a, b in zip(first, second, strict=True):
        if a is not None and b is not None and a != b:
            return None
        result.append(a if a is not None else b)
    return tuple(result)


@dataclass(slots=True)
class _Trace:
    block: Block = field(repr=False)
    source_type: VectorType | None = None
    # Also read the active lanes of masked loads with constant masks.
    masked: MaskedLanes | None = field(default=None, repr=False)
    remaining: int = 512
    depth: int = 0
    cache: dict[tuple[Value, int], Bytes | None] = field(
        default_factory=dict, repr=False
    )

    def lane(self, value: Value, lane: int) -> Bytes | None:
        key = value, lane
        if key in self.cache:
            return self.cache[key]
        self.remaining -= 1
        shape = _shape(value)
        if (
            self.remaining < 0
            or self.depth >= 64
            or shape is None
            or not 0 <= lane < shape[0]
        ):
            return None
        self.cache[key] = None
        self.depth += 1
        result = self._lane(value, lane, shape[1])
        self.depth -= 1
        self.cache[key] = result
        return result

    def _lane(self, value: Value, lane: int, size: int) -> Bytes | None:
        if _constant(value, lane) == 0:
            return (None,) * size
        if self.source_type is not None and g.value_type(value) == self.source_type:
            if g.is_undef_or_poison(value):
                return None
            return ((value, lane),)
        operation = g.defining_op(value)
        if operation is None or operation.block is not self.block:
            return None
        if self.source_type is None and unordered_load(operation):
            return tuple((value, lane * size + byte) for byte in range(size))
        if self.source_type is None and self.masked is not None:
            known = self.masked(operation)
            if known is not None:
                if not known[1][lane]:
                    return None
                return tuple((value, lane * size + byte) for byte in range(size))
        if operation.name is ops.I_Or:
            a, b = g.data_inputs(operation)
            return _merge(self.lane(a, lane), self.lane(b, lane))
        if operation.name in (ops.I_ZExt, ops.I_Trunc):
            source = self.lane(operation.operands[0].value, lane)
            if source is not None:
                return (source + (None,) * size)[:size]
        elif operation.name is ops.I_Shl:
            source, count = g.data_inputs(operation)
            shift = _constant(count, lane)
            if shift is None or not 0 <= shift < 8 * size or shift % 8:
                return None
            data = self.lane(source, lane)
            if data is not None:
                return ((None,) * (shift // 8) + data)[:size]
        elif operation.name is ops.I_ShuffleVector:
            mask = g.vector_mask(value)
            if mask is None or mask[lane] is None:
                return None
            a, b, _ = g.data_inputs(operation)
            typ = g.value_type(a)
            assert isinstance(typ, VectorType)
            index = mask[lane]
            assert index is not None
            return self.lane(
                a if index < typ.num_elements else b, index % typ.num_elements
            )
        elif operation.name is ops.I_InsertElement:
            vector, element, index = g.data_inputs(operation)
            number = g.int_constant(index)
            shape = _shape(value)
            assert shape is not None
            if number is not None and 0 <= number < shape[0]:
                return (
                    self.lane(element, 0) if number == lane else self.lane(vector, lane)
                )
        elif operation.name is ops.I_ExtractElement:
            vector, index = g.data_inputs(operation)
            number = g.int_constant(index)
            if number is not None:
                return self.lane(vector, number)
        return None


def byte_columns(
    root: Operation, source_type: VectorType
) -> tuple[Value, list[Operation], list[int]] | None:
    """Trace a vector OR to one byte vector, with -1 for known zero.

    Each intermediate must die with the root. The cache records parents
    before children, so a caller can retire the tree in that order.
    """
    assert source_type.element_type == IntegerType(8)
    trace = _Trace(root.block, source_type)
    result = root.results[0]
    typ = g.value_type(result)
    assert isinstance(typ, VectorType)
    source = None
    mask: list[int] = []
    for lane in range(typ.num_elements):
        part = trace.lane(result, lane)
        if part is None:
            return None
        for byte in part:
            if byte is None:
                mask.append(-1)
                continue
            value, offset = byte
            if source is not None and source is not value:
                return None
            source = value
            mask.append(offset)
    if source is None:
        return None
    chain = []
    for value in dict.fromkeys(v for v, _ in trace.cache):
        # Shifts and truncations can discard every byte of a traced input.
        # All trace leaves stay outside the chain, even those absent from
        # the mask. Their definitions need not be pure or even operations.
        if g.value_type(value) == source_type or g.matches(
            value, ops.I_Constant, ops.I_IConst
        ):
            continue
        if value is not result and len(value.uses) != 1:
            return None
        chain.append(g.operation(value))
    return source, chain, mask


def _bytes(
    operation: Operation, max_bytes: int, masked: MaskedLanes | None = None
) -> Bytes | None:
    if not operation.results:
        return None
    result = operation.results[0]
    shape = _shape(result)
    if shape is None:
        return None
    trace = _Trace(operation.block, masked=masked)
    typ = g.value_type(result)
    if operation.name is ops.I_Or and isinstance(typ, VectorType):
        if shape[1] < 2 or shape[0] * shape[1] > max_bytes:
            return None
        parts = [trace.lane(result, lane) for lane in range(shape[0])]
        if any(part is None for part in parts):
            return None
        return tuple(byte for part in parts if part is not None for byte in part)
    if operation.name is not ops.I_BuiltinCall or not isinstance(typ, IntegerType):
        return None
    name = operation.props(BuiltinCallProperties).callee_name
    if not name.startswith("llvm.vector.reduce.or.") or shape[1] > max_bytes:
        return None
    arguments = g.call_arguments(operation)
    if len(arguments) != 1:
        return None
    source = arguments[0]
    source_shape = _shape(source)
    if source_shape is None or source_shape[1] != shape[1]:
        return None
    merged: Bytes | None = (None,) * shape[1]
    for lane in range(source_shape[0]):
        merged = _merge(merged, trace.lane(source, lane))
        if merged is None:
            break
    return merged


def _combine(
    operation: Operation,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> bool:
    block = operation.block
    sources = _bytes(operation, max_bytes)
    if sources is None or not sources or any(byte is None for byte in sources):
        return False
    loaded = [(g.operation(b[0]), b[1]) for b in sources if b is not None]
    first, offset = loaded[0]
    if not _contiguous(loaded, block, layout, policy, None):
        return False
    loads = {load for load, _ in loaded}
    last = _last_reader(loaded, loads, layout, policy)
    if last is None:
        return False
    state = input_state(last)
    pointer = first.operands[0].value
    # Do not introduce a dependency cycle through an address computed by
    # one of the reads whose outgoing observations are being joined.
    pending, seen = [pointer], set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if len(seen) > 64:
            return False
        owner = g.defining_op(value)
        if owner in loads:
            return False
        if owner is not None and owner.block is block:
            pending.extend(operand.value for operand in owner.operands)
    typ = g.value_type(operation.results[0])
    if offset:
        pointer_type = g.value_type(pointer)
        assert isinstance(pointer_type, PointerType)
        bits = layout.index_size_bits(pointer_type.address_space_id)
        pointer = build_value(
            block,
            I_PtrAdd,
            pointer_type,
            (pointer, build_iconst(function_of(operation), IntegerType(bits), offset)),
            MIOperationProperties(),
        )
    original = state_result(last)
    users = tuple(original.uses)
    replacement, output = build_values(
        block,
        ops.I_Load,
        (typ, type_state),
        (pointer, state),
        LoadProperties(
            align=gcd(first.props(ops.MemoryAccessProperties).align or 1, offset)
        ),
    )
    joined = join_states(block, (original, output))
    for user in users:
        user.set(joined)
    replace_pure(operation, replacement)
    return True


def _address(load: Operation, masked: MaskedLanes | None) -> Value | None:
    if load.name is ops.I_Load:
        return load.operands[0].value
    known = masked(load) if masked is not None else None
    return None if known is None else known[0]


def _contiguous(
    loaded: list[tuple[Operation, int]],
    block: Block,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    masked: MaskedLanes | None,
) -> bool:
    """Whether the bytes, in order, are those of consecutive addresses, all
    read in `block`."""
    first, offset = loaded[0]
    pointer = _address(first, masked)
    start = None if pointer is None else memory_address(pointer, layout, policy)
    if start is None:
        return False
    for number, (load, byte) in enumerate(loaded):
        pointer = _address(load, masked)
        if load.block is not block or pointer is None:
            return False
        address = memory_address(pointer, layout, policy)
        if address is None:
            return False
        distance = address_difference(start, address)
        if distance is None or distance + byte != offset + number:
            return False
    return True


# The operations through which masked_load_tiling() looks for the OR or
# OR reduction that combines bytes.
_TILING_STEPS = frozenset(
    (
        ops.I_Or,
        ops.I_ZExt,
        ops.I_Trunc,
        ops.I_Shl,
        ops.I_ShuffleVector,
        ops.I_InsertElement,
        ops.I_ExtractElement,
    )
)


def masked_load_tiling(
    call: Operation,
    masked: MaskedLanes,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> int:
    """The size of the largest complete tiling, as combine_loaded_bytes()
    replaces one, that reads the active lanes of `call`, a masked load
    with a constant mask that `masked` describes, together with ordinary
    loads and other such masked loads of its block; 0 for none. The
    combine sees the tiling once the masked loads are expanded into loads
    of their lanes; only it proves that the bytes are unchanged."""
    if not layout.little_endian or masked(call) is None:
        return 0
    block = call.block
    pending = [call.results[0]]
    seen: set[Operation] = set()
    best = 0
    while pending and len(seen) < 64:
        value = pending.pop()
        for use in value.uses:
            if not isinstance(use, OpOperand):
                continue
            user = use.owner
            if (
                not isinstance(user, Operation)
                or user.block is not block
                or user in seen
            ):
                continue
            seen.add(user)
            reduction = user.name is ops.I_BuiltinCall and user.props(
                BuiltinCallProperties
            ).callee_name.startswith("llvm.vector.reduce.or.")
            if user.name not in _TILING_STEPS and not reduction:
                continue
            if user.name is ops.I_Or or reduction:
                sources = _bytes(user, max_bytes, masked)
                if (
                    sources
                    and len(sources) > best
                    and all(byte is not None for byte in sources)
                    and any(b is not None and b[0] is call.results[0] for b in sources)
                ):
                    loaded = [(g.operation(b[0]), b[1]) for b in sources if b]
                    if _contiguous(loaded, block, layout, policy, masked):
                        best = len(sources)
            if not reduction:
                pending.append(user.results[0])
    return best


def _state_ancestors(
    values: list[Value], block: Block, budget: int
) -> set[Value] | None:
    pending = values.copy()
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if len(seen) > budget:
            return None
        owner = value.owner
        if isinstance(owner, Operation) and owner.block is block:
            pending.extend(
                operand.value
                for operand in owner.operands
                if operand.value.type is type_state
            )
    return seen


def _last_reader(
    loaded: list[tuple[Operation, int]],
    loads: set[Operation],
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> Operation | None:
    """The load of `loads` at whose state one read can replace them all:
    one that the state graph orders behind the others, at which each of
    them would read the same bytes, and whose output their observers wait
    for. Loads of one state all qualify by order; the one of the highest
    byte is tried first."""
    budget = policy.move_work
    tried: set[Operation] = set()
    for candidate, _ in reversed(loaded):
        if candidate in tried:
            continue
        tried.add(candidate)
        state = input_state(candidate)
        before = _state_ancestors([state], candidate.block, budget)
        if before is None:
            return None
        if (
            all(input_state(load) in before for load in loads)
            and all(load_unchanged_at(load, state, layout, policy) for load in loads)
            and _observers_ordered(loads, candidate, before, budget)
        ):
            return candidate
    return None


def _observers_ordered(
    loads: set[Operation], last: Operation, before: set[Value], budget: int
) -> bool:
    # `last` reads behind the other loads, whose states `before` holds with
    # their ancestors. Earlier readers' observers must either precede that
    # frontier (the contents proof covers intervening writes) or wait for
    # the last reader's output, whose observers will also wait for the
    # replacement read.
    predecessors = {value.owner for value in before}
    output = state_result(last)
    remaining = budget
    for load in loads:
        if load is last:
            continue
        for use in state_result(load).uses:
            remaining -= 1
            if remaining < 0 or not isinstance(use, OpOperand):
                return False
            owner = use.owner
            if owner is last or owner in predecessors:
                continue
            if not isinstance(owner, Operation) or owner.block is not last.block:
                return False
            inputs = [
                operand.value
                for operand in owner.operands
                if operand.value.type is type_state
            ]
            ancestors = _state_ancestors(inputs, last.block, budget)
            if ancestors is None or output not in ancestors:
                return False
    return True


def combine_loaded_bytes(
    function: MIFunction, max_bytes: int, policy: DisambiguationPolicy
) -> bool:
    """Replace complete byte tilings; the target authorizes unaligned reads."""
    layout = function.data_layout
    if not layout.little_endian or max_bytes < 2:
        return False
    changed = False
    for block in function:
        for operation in reversed(tuple(block.operations)):
            if operation.name in (ops.I_Or, ops.I_BuiltinCall):
                changed |= _combine(operation, layout, policy, max_bytes)
    if changed:
        # Retire dead reconstruction before legalization expands its vectors.
        remove_unread_loads(function)
    return changed
