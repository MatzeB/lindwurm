"""Recover exact contiguous loads from integer byte reconstruction.

Run before vector type legalization, after masked accesses have expanded.
Follow bytes through constant shuffles, inserts, zero extensions,
byte shifts and ORs, including OR reductions. A complete native-order tiling
becomes one load of the result type, within the target's unaligned size limit.
No byte outside the original ordinary loads is read. All source bytes must
be unchanged at the latest source load's input state; its outgoing observers
also wait for the replacement read. Earlier observers must precede that
frontier or wait for its outgoing state. Shared computations remain valid.
The bounded, memoized query rejects unknown bytes, holes and permutations.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from math import gcd

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build, build_iconst, build_value, function_of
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
# means unknown. A loaded byte names its original access and memory offset.
type Byte = tuple[Operation, int] | None
type Bytes = tuple[Byte, ...]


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
        operation = g.defining_op(value)
        if operation is None or operation.block is not self.block:
            return None
        if unordered_load(operation):
            return tuple((operation, lane * size + byte) for byte in range(size))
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


def _bytes(operation: Operation, max_bytes: int) -> Bytes | None:
    if not operation.results:
        return None
    result = operation.results[0]
    shape = _shape(result)
    if shape is None:
        return None
    trace = _Trace(operation.block)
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
    loaded = [byte for byte in sources if byte is not None]
    first, offset = loaded[0]
    start = memory_address(first.operands[0].value, layout, policy)
    if start is None:
        return False
    for number, (load, byte) in enumerate(loaded):
        address = memory_address(load.operands[0].value, layout, policy)
        if address is None:
            return False
        distance = address_difference(start, address)
        if distance is None or distance + byte != offset + number:
            return False
    loads = {load for load, _ in loaded}
    if any(load.block is not block for load in loads):
        return False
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
    replacement = build(
        block,
        ops.I_Load,
        typ,
        (pointer,),
        LoadProperties(
            align=gcd(first.props(ops.MemoryAccessProperties).align or 1, offset)
        ),
    )
    replacement.add_operand(state)
    output = replacement.add_result(type_state)
    joined = join_states(block, (original, output))
    for user in users:
        user.set(joined)
    replace_pure(operation, replacement.results[0])
    return True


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
