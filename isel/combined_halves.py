"""Combine the two halves of a word that are computed apart into one
computation on the word, before scalar legalization.

A two-field struct that SROA split and that is returned in one register
ends in `zext lo | zext hi << w`, each half loading its field and applying
the same bitwise operations. Where the halves are one tree of AND, OR and
XOR whose leaves pair up, the tree runs once, on words. A pair of leaves is

- two loads of the halves' bytes, the low half's first in the layout's
  byte order: one load of the word;
- two constants: the constant word of both;
- the halves of one word, `trunc x` and `trunc (x >> w)`: `x`.

`combine_halves()` takes the join, an OR or ADD of the disjoint halves.
`combine_half_test()` takes the zero and all-ones tests `(lo | hi) == 0` and
`(lo & hi) == -1`, and their negations, which hold for the word as they do
for the pair. Both need at least one pair of loads.

A half has 8, 16 or 32 bits; the target allows the word's width with its
largest profitable unaligned access. Each node of the halves has no other
user, so that nothing narrow survives. The loads are neither volatile nor
atomic and lie in the join's block. Two loads of one state read the word
there. Of loads at different states, the earlier one's bytes must be
unchanged at the later one's state (isel/memory_disambiguate.py), and its
state output must lead there alone, each state on the way read by one
operation: no write that only the earlier load ordered can then come
before the word's load.

`load_vector_as_integer()` loads a vector of 2, 4 or 8 bytes as the integer
its users read, when each user is a bitcast to that integer or a store of
the vector, so that x86 loads into a general register rather than into an
XMM register and then moves it out.

See doc/load_store_combining.md.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.byte_combine import depends_on
from isel.generic_ops import CompareProperties, MemoryAccessProperties
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    address_difference,
    load_unchanged_at,
    memory_address,
)
from isel.rewrite_utils import emit
from isel.unread_loads import unordered_load
from llvm_ir.constant_pool import signed_integer
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, VectorType, typ_i1
from mir.mistate import input_state, optional_input_state, state_result, type_state

_LOGIC = (ops.I_And, ops.I_Or, ops.I_Xor)
# Operations of both halves together.
_MAX_NODES = 32
# Pairs a match may try, counting those it gives up: trying both orders of
# a commuted operation's operands could otherwise grow exponentially.
_MAX_PAIRS = 128
# State operations between two loads at different states.
_MAX_CHAIN = 16


@dataclass(slots=True, frozen=True)
class _WordLoad:
    """Two loads of the low and the high half of a word."""

    low: Operation
    high: Operation
    # The load whose state the word is read at.
    later: Operation


@dataclass(slots=True, frozen=True)
class _WordConstant:
    value: int


@dataclass(slots=True, frozen=True)
class _Word:
    """A word whose halves were split apart."""

    value: Value


@dataclass(slots=True, frozen=True)
class _WordLogic:
    name: OperationName
    left: _Plan
    right: _Plan


type _Plan = _WordLoad | _WordConstant | _Word | _WordLogic


@dataclass(slots=True)
class _Match:
    layout: DataLayout
    policy: DisambiguationPolicy
    block: Block
    # The width of a half.
    bits: int
    # The narrow operations that the word's tree replaces, users first.
    nodes: list[Operation] = field(default_factory=list)
    loads: list[_WordLoad] = field(default_factory=list)
    pairs: int = 0

    def take(self, value: Value) -> Operation | None:
        """The definition of a node that only the halves read."""
        operation = g.defining_op(value)
        if (
            operation is None
            or operation.block is not self.block
            or len(value.uses) != 1
            or len(self.nodes) >= _MAX_NODES
        ):
            return None
        self.nodes.append(operation)
        return operation

    def undo(self, nodes: int, loads: int) -> None:
        del self.nodes[nodes:]
        del self.loads[loads:]


def _half_bits(value: Value) -> int | None:
    typ = g.value_type(value)
    if isinstance(typ, IntegerType) and typ.bits in (8, 16, 32):
        return typ.bits
    return None


def _match_pair(match: _Match, low: Value, high: Value) -> _Plan | None:
    """The plan of the word whose halves are `low` and `high`."""
    match.pairs += 1
    if match.pairs > _MAX_PAIRS:
        return None
    low_constant = g.int_constant(low)
    high_constant = g.int_constant(high)
    if low_constant is not None and high_constant is not None:
        bits = match.bits
        mask = (1 << bits) - 1
        word = (high_constant & mask) << bits | low_constant & mask
        return _WordConstant(signed_integer(word, 2 * bits))
    if low_constant is not None or high_constant is not None:
        return None
    split = _split_word(match, low, high)
    if split is not None:
        return split
    nodes, loads = len(match.nodes), len(match.loads)
    low_op = match.take(low)
    high_op = match.take(high)
    plan: _Plan | None = None
    if low_op is not None and high_op is not None and low_op.name is high_op.name:
        if low_op.name is ops.I_Load:
            plan = _match_loads(match, low_op, high_op)
        elif low_op.name in _LOGIC:
            plan = _match_logic(match, low_op, high_op)
    if plan is None:
        match.undo(nodes, loads)
    return plan


def _match_logic(match: _Match, low: Operation, high: Operation) -> _Plan | None:
    """The same operation on pairs of operands, in either order."""
    a, b = g.data_inputs(low)
    c, d = g.data_inputs(high)
    nodes, loads = len(match.nodes), len(match.loads)
    for x, y in ((c, d), (d, c)):
        left = _match_pair(match, a, x)
        right = None if left is None else _match_pair(match, b, y)
        if left is not None and right is not None:
            return _WordLogic(low.name, left, right)
        match.undo(nodes, loads)
    return None


def _split_word(match: _Match, low: Value, high: Value) -> _Word | None:
    """`x` if the halves are `trunc x` and `trunc (x >> w)` of a word."""
    bits = match.bits
    if not g.matches(low, ops.I_Trunc) or not g.matches(high, ops.I_Trunc):
        return None
    word = g.input_value(low, 0)
    shifted = g.input_value(high, 0)
    if (
        len(low.uses) != 1
        or len(high.uses) != 1
        or g.value_type(word) != IntegerType(2 * bits)
        or not g.matches(shifted, ops.I_LShr, ops.I_AShr)
        or g.input_value(shifted, 0) is not word
        or g.int_constant(g.input_value(shifted, 1)) != bits
    ):
        return None
    match.nodes += (g.operation(low), g.operation(high))
    if len(shifted.uses) == 1:
        match.nodes.append(g.operation(shifted))
    return _Word(word)


def _match_loads(match: _Match, low: Operation, high: Operation) -> _WordLoad | None:
    if not unordered_load(low) or not unordered_load(high):
        return None
    layout, policy = match.layout, match.policy
    low_address = memory_address(low.operands[0].value, layout, policy)
    high_address = memory_address(high.operands[0].value, layout, policy)
    if low_address is None or high_address is None:
        return None
    first, second = (
        (low_address, high_address)
        if layout.little_endian
        else (high_address, low_address)
    )
    if address_difference(first, second) != match.bits // 8:
        return None
    low_state = optional_input_state(low)
    high_state = optional_input_state(high)
    if low_state is None or high_state is None:
        return None
    if low_state is high_state or (
        _leads_to(low, high_state)
        and load_unchanged_at(low, high_state, layout, policy)
    ):
        later = high
    elif _leads_to(high, low_state) and load_unchanged_at(
        high, low_state, layout, policy
    ):
        later = low
    else:
        return None
    plan = _WordLoad(low, high, later)
    match.loads.append(plan)
    return plan


def _leads_to(load: Operation, state: Value) -> bool:
    """Whether the load's state output reaches `state` alone: each state on
    the way has one user, an operation of the block with one state result."""
    current = state_result(load)
    for _ in range(_MAX_CHAIN):
        if current is state:
            return True
        if len(current.uses) != 1:
            return False
        use = current.uses[0]
        if not isinstance(use, OpOperand) or use.owner.block is not load.block:
            return False
        results = [r for r in use.owner.results if r.type is type_state]
        if len(results) != 1:
            return False
        current = results[0]
    return False


def _match_word(
    low: Value,
    high: Value,
    anchor: Operation,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> tuple[_Match, _Plan] | None:
    bits = _half_bits(low)
    if bits is None or bits // 4 > max_bytes or g.value_type(high) != g.value_type(low):
        return None
    match = _Match(layout, policy, anchor.block, bits)
    plan = _match_pair(match, low, high)
    # Without a pair of loads there is no access to combine; other rules
    # see the arithmetic as such.
    if plan is None or not match.loads:
        return None
    # A word's load reads the address of the half at the lower one at the
    # later load's state, whose output it takes over. That address may not
    # depend on the loads replaced, as through a read of the later state.
    # The state comes before the later load's, which the old loads only
    # read, and their values have no users but the halves.
    replaced = {load for pair in match.loads for load in (pair.low, pair.high)}
    for pair in match.loads:
        first = pair.low if layout.little_endian else pair.high
        if depends_on([first.operands[0].value], replaced):
            return None
    return match, plan


def _emit(
    anchor: Operation,
    name: OperationName,
    typ: IntegerType,
    operands: tuple[Value, ...],
    **attributes: Any,
) -> Value:
    """A new operation before `anchor` with only the given attributes: it
    copies no flags from an operation of its opcode."""
    operation = emit(anchor.block, name, typ, operands, before=anchor, **attributes)
    return operation.results[0]


def _build(match: _Match, plan: _Plan, anchor: Operation) -> Value:
    typ = IntegerType(2 * match.bits)
    if isinstance(plan, _WordConstant):
        return _emit(anchor, ops.I_IConst, typ, (), value=plan.value)
    if isinstance(plan, _Word):
        return plan.value
    if isinstance(plan, _WordLoad):
        return _load_word(match, plan, typ, anchor)
    left = _build(match, plan.left, anchor)
    right = _build(match, plan.right, anchor)
    return _emit(anchor, plan.name, typ, (left, right))


def _load_word(
    match: _Match, plan: _WordLoad, typ: IntegerType, anchor: Operation
) -> Value:
    """Load the word at the later load's state. The later load's state
    output becomes the word load's; the earlier one's, which leads there,
    is bypassed."""
    first = plan.low if match.layout.little_endian else plan.high
    load = emit(
        anchor.block,
        ops.I_Load,
        typ,
        (first.operands[0].value,),
        state=input_state(plan.later),
        before=anchor,
        align=first.props(MemoryAccessProperties).align or 1,
    )
    output = state_result(load)
    earlier = plan.high if plan.later is plan.low else plan.low
    replace_uses_with(state_result(plan.later), output)
    if input_state(earlier) is input_state(load):
        replace_uses_with(state_result(earlier), output)
    else:
        replace_uses_with(state_result(earlier), input_state(earlier))
    return load.results[0]


def _finish(operation: Operation, value: Value, nodes: list[Operation]) -> None:
    """Replace `operation` by `value` and erase the narrow operations."""
    replace_uses_with(operation.results[0], value)
    invalidate_operation(operation)
    for node in nodes:
        invalidate_operation(node)


def _halves(operation: Operation) -> tuple[Value, Value, list[Operation]] | None:
    """`(lo, hi, nodes)` of a join `zext lo | zext hi << w` of two w-bit
    halves; the nodes are the extensions and the shift."""
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType) or typ.bits not in (16, 32, 64):
        return None
    inputs = g.data_inputs(operation)
    for shifted, extended in (inputs, inputs[::-1]):
        if (
            not g.matches(shifted, ops.I_Shl)
            or not g.matches(extended, ops.I_ZExt)
            or len(shifted.uses) != 1
            or len(extended.uses) != 1
        ):
            continue
        high_extended = g.input_value(shifted, 0)
        if not g.matches(high_extended, ops.I_ZExt) or len(high_extended.uses) != 1:
            continue
        low = g.input_value(extended, 0)
        high = g.input_value(high_extended, 0)
        bits = typ.bits // 2
        if (
            g.value_type(low) != IntegerType(bits)
            or g.value_type(high) != IntegerType(bits)
            or g.int_constant(g.input_value(shifted, 1)) != bits
        ):
            continue
        nodes = [
            g.operation(shifted),
            g.operation(extended),
            g.operation(high_extended),
        ]
        return low, high, nodes
    return None


def combine_halves(
    operation: Operation,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> bool:
    """Compute a join of two halves on the word; see the module docstring."""
    if operation.name not in (ops.I_Or, ops.I_Add):
        return False
    halves = _halves(operation)
    if halves is None:
        return False
    low, high, joins = halves
    found = _match_word(low, high, operation, layout, policy, max_bytes)
    if found is None:
        return False
    match, plan = found
    _finish(operation, _build(match, plan, operation), joins + match.nodes)
    return True


# The tests the halves' join answers for the word: (predicate, join,
# constant).
_HALF_TESTS = {
    (Predicate.EQ, ops.I_Or, 0),
    (Predicate.NE, ops.I_Or, 0),
    (Predicate.EQ, ops.I_And, -1),
    (Predicate.NE, ops.I_And, -1),
}


def combine_half_test(
    operation: Operation,
    layout: DataLayout,
    policy: DisambiguationPolicy,
    max_bytes: int,
) -> bool:
    """Test the word for zero or all ones instead of the join of its halves."""
    if operation.name is not ops.I_ICmp:
        return False
    joined, constant = g.data_inputs(operation)
    predicate = operation.props(CompareProperties).pred
    value = g.int_constant(constant)
    join = g.defining_op(joined)
    if (
        value is None
        or join is None
        or (predicate, join.name, value) not in _HALF_TESTS
        or len(joined.uses) != 1
        or join.block is not operation.block
    ):
        return False
    a, b = g.data_inputs(join)
    for low, high in ((a, b), (b, a)):
        found = _match_word(low, high, operation, layout, policy, max_bytes)
        if found is None:
            continue
        match, plan = found
        word = _build(match, plan, operation)
        typ = IntegerType(2 * match.bits)
        bound = _emit(operation, ops.I_IConst, typ, (), value=value)
        test = _emit(operation, ops.I_ICmp, typ_i1, (word, bound), pred=predicate)
        _finish(operation, test, [join, *match.nodes])
        return True
    return False


def load_vector_as_integer(operation: Operation, layout: DataLayout) -> bool:
    """Load the vector a bitcast reads as its integer, if every user of the
    load is such a bitcast or stores the vector."""
    if operation.name is not ops.I_BitCast:
        return False
    vector = g.input_value(operation.results[0], 0)
    typ = g.value_type(operation.results[0])
    load = g.defining_op(vector)
    vector_type = g.value_type(vector)
    if (
        load is None
        or not unordered_load(load)
        or not isinstance(typ, IntegerType)
        or typ.bits not in (16, 32, 64)
        or not isinstance(vector_type, VectorType)
        or vector_type.scalable
    ):
        return False
    try:
        if layout.store_size(vector_type) != typ.bits // 8:
            return False
    except LayoutError:
        return False
    casts: list[Operation] = []
    stores: list[OpOperand] = []
    for use in vector.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name is ops.I_BitCast and g.value_type(user.results[0]) == typ:
            casts.append(user)
        elif user.name is ops.I_Store and use is user.operands[0]:
            props = user.props(MemoryAccessProperties)
            if props.volatile or props.ordering is not None:
                return False
            stores.append(use)
        else:
            return False
    props = load.props(MemoryAccessProperties)
    word = emit(
        load.block,
        ops.I_Load,
        typ,
        (load.operands[0].value,),
        state=input_state(load),
        before=load,
        align=props.align or 1,
    )
    replace_uses_with(state_result(load), state_result(word))
    for use in stores:
        use.set(word.results[0])
    for cast in casts:
        replace_uses_with(cast.results[0], word.results[0])
        invalidate_operation(cast)
    invalidate_operation(load)
    return True
