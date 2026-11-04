"""Bounded byte-address and read-preservation queries in unscheduled generic MIR.

An address is one pointer base plus same-width affine integer terms and a
modular displacement. Only PtrAdd, Add/Sub, constant Mul/Shl and constants
are opened; other values remain opaque identity terms. Distinct copies of
one GlobalValue share a base. Narrow pointer-index arithmetic stays opaque.

accesses_disjoint() is the one alias query: two byte ranges are disjoint
when the same base gives them a known distance that keeps them apart, or
when their bases are different objects in LLVM's sense (BasicAA's
isIdentifiedObject): allocas, globals other than aliases, results of
`noalias` calls and `noalias` or `byval` arguments of the function. Each
of these cannot be reached from another, and none of the function's own
objects can be reached from a plain argument. No object bounds or capture
facts are used; anything else may alias.

load_unchanged_at() proves that an ordinary load's byte range retains its
contents at another explicit state. Every required path must reach its original
input through ordinary reads or proven-disjoint ordinary stores in one block.
Unknown effects, synchronization and the work budget reject the query.
stored_load_value() uses the same walk to find a same-type reaching value
on every required path. Both queries share byte-address disambiguation. This
proves contents only: consumers must separately preserve outgoing observations
and check dependency cycles when contracting or moving memory operations.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.globals import GlobalAlias, GlobalValue
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mifunction import MIFunction
from mir.mistate import input_state, optional_input_state
from mir.state_join import STATE_JOIN


@dataclass(slots=True, frozen=True)
class DisambiguationPolicy:
    """Which proofs the queries may use and how far their searches go.

    A target chooses one for its functions (x86: `X86Policy.disambiguation`);
    the generic rewrites and instruction selection pass it to every query
    here and to moving a load (isel/mir_state.py). Turning a proof off makes
    the query answer "may alias" where only that proof would separate two
    accesses; a work limit makes a search give up, which answers the same.
    """

    # Two addresses on one base at a known distance.
    same_base: bool = True
    # Different underlying objects, by LLVM's BasicAA rules.
    distinct_objects: bool = True
    # Values memory_address() may open for one pointer.
    address_work: int = 64
    # State references one walk over the state graph may visit, duplicate
    # join edges included.
    state_work: int = 64
    # Incoming edges pointer_difference() compares for two block arguments.
    argument_edges: int = 32
    # Values each dependency walk of moving a load may visit.
    move_work: int = 256


DEFAULT_DISAMBIGUATION = DisambiguationPolicy()

# Named sets of proofs, for drivers that compare what each contributes.
DISAMBIGUATION_CHOICES = {
    "all": DEFAULT_DISAMBIGUATION,
    "same-base": DisambiguationPolicy(distinct_objects=False),
    "objects": DisambiguationPolicy(same_base=False),
    "none": DisambiguationPolicy(same_base=False, distinct_objects=False),
}


@dataclass(slots=True)
class MemoryAddress:
    base: Value = field(repr=False)
    bits: int
    address_space: int
    offset: int = 0
    terms: dict[Value, int] = field(default_factory=dict, repr=False)


def _index_terms(address: MemoryAddress, value: Value, budget: int) -> int | None:
    pending = [(value, 1)]
    while pending:
        value, scale = pending.pop()
        budget -= 1
        if budget < 0 or g.value_type(value) != IntegerType(address.bits):
            return None
        constant = g.int_constant(value)
        if constant is not None:
            address.offset += scale * constant
            continue
        if g.matches(value, ops.I_Add, ops.I_Sub):
            left, right = g.data_inputs(g.operation(value))
            pending.append((left, scale))
            pending.append((right, -scale if g.matches(value, ops.I_Sub) else scale))
            continue
        if g.matches(value, ops.I_Mul, ops.I_Shl):
            left, right = g.data_inputs(g.operation(value))
            amount = g.int_constant(right)
            if amount is None and g.matches(value, ops.I_Mul):
                left, right = right, left
                amount = g.int_constant(right)
            if amount is not None:
                if g.matches(value, ops.I_Shl):
                    if not 0 <= amount < address.bits:
                        return None
                    amount = 1 << amount
                pending.append((left, scale * amount))
                continue
        address.terms[value] = address.terms.get(value, 0) + scale
    return budget


def memory_address(
    pointer: Value, layout: DataLayout, policy: DisambiguationPolicy
) -> MemoryAddress | None:
    """The pointer's bounded affine address, or None when the policy's
    address work runs out."""
    typ = g.value_type(pointer)
    assert isinstance(typ, PointerType)
    bits = layout.pointer_size_bits(typ.address_space_id)
    address = MemoryAddress(pointer, bits, typ.address_space_id)
    if layout.index_size_bits(typ.address_space_id) != bits:
        return address
    budget = policy.address_work
    while g.matches(address.base, ops.I_PtrAdd):
        base, index = g.data_inputs(g.operation(address.base))
        remaining = _index_terms(address, index, budget - 1)
        if remaining is None:
            return None
        budget = remaining
        address.base = base
    mask = (1 << bits) - 1
    address.offset &= mask
    address.terms = {
        value: coefficient & mask
        for value, coefficient in address.terms.items()
        if coefficient & mask
    }
    return address


def address_difference(first: MemoryAddress, second: MemoryAddress) -> int | None:
    """Second minus first modulo their pointer width, if the bases/terms agree."""
    if (
        first.bits != second.bits
        or first.address_space != second.address_space
        or first.terms != second.terms
    ):
        return None
    if first.base is not second.base:
        base = g.payload(first.base)
        if not isinstance(base, GlobalValue) or base is not g.payload(second.base):
            return None
    return (second.offset - first.offset) & ((1 << first.bits) - 1)


def disjoint_ranges(
    first: MemoryAddress, first_size: int, second: MemoryAddress, second_size: int
) -> bool:
    """Prove two byte ranges disjoint, including modular address wraparound."""
    distance = address_difference(first, second)
    return (
        distance is not None
        and first_size <= distance <= (1 << first.bits) - second_size
    )


# Kinds of underlying objects. An IDENTIFIED object is distinct from every
# other identified object; a LOCAL one (an alloca, a fresh allocation, a
# `noalias` or `byval` argument) also from whatever a plain ARGUMENT points
# to, since the caller cannot pass in what the function itself creates or
# what `noalias` keeps to itself.
_ARGUMENT, _GLOBAL, _LOCAL = range(3)


def _function_of(value: Value) -> MIFunction | None:
    owner = value.owner
    block = owner if isinstance(owner, Block) else getattr(owner, "block", None)
    parent = getattr(block, "parent", None)
    return parent if isinstance(parent, MIFunction) else None


def _argument_attribute_names(argument: Value) -> frozenset[str] | None:
    """The attributes of the LLVM argument an entry block argument stands
    for, while the entry block's arguments still correspond to them."""
    function = _function_of(argument)
    if function is None or not isinstance(function.declaration, Function):
        return None
    declaration = function.declaration
    entry = function.entry()
    if argument.owner is not entry or argument.number == 0:
        return None
    if len(entry.arguments) - 1 != len(declaration.arguments):
        return None
    source = declaration.arguments[argument.number - 1]
    if not isinstance(source.type, PointerType):
        return None
    return frozenset(a.name for a in source.attributes if not a.is_string)


def _noalias_call(operation: Operation) -> bool:
    if operation.name not in (ops.I_Call, ops.I_BuiltinCall):
        return False
    props = g.call_properties(operation)
    attributes = [*props.return_attributes, *props.callee_return_attributes]
    if operation.name is ops.I_Call:
        target = g.payload(operation.operands[0].value)
        if isinstance(target, Function):
            attributes.extend(target.return_attributes)
    return any(a.name == "noalias" and not a.is_string for a in attributes)


def underlying_object(base: Value) -> tuple[int, object] | None:
    """The kind and identity of the object an address base points into, if
    LLVM's alias rules name one; None for a pointer from anywhere."""
    owner = base.owner
    if isinstance(owner, Block):
        names = _argument_attribute_names(base)
        if names is None:
            return None
        if "noalias" in names or "byval" in names:
            return _LOCAL, base
        return _ARGUMENT, base
    assert isinstance(owner, Operation)
    if owner.name is ops.I_Alloca:
        return _LOCAL, owner
    if owner.name is ops.I_ThreadLocal:
        return _GLOBAL, g.thread_local_variable(base)
    payload = g.payload(base)
    if isinstance(payload, GlobalValue):
        if isinstance(payload, GlobalAlias):
            return None
        return _GLOBAL, payload
    if _noalias_call(owner):
        return _LOCAL, owner
    return None


def distinct_objects(first: Value, second: Value) -> bool:
    """Whether the two address bases point into different objects."""
    a, b = underlying_object(first), underlying_object(second)
    if a is None or b is None or a[1] is b[1]:
        return False
    if a[0] == _ARGUMENT and b[0] == _ARGUMENT:
        return False
    if _ARGUMENT in (a[0], b[0]):
        return _LOCAL in (a[0], b[0])
    return True


def accesses_disjoint(
    first: Value,
    first_size: int,
    second: Value,
    second_size: int,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> bool:
    """Whether accesses of these sizes at two pointers never share a byte,
    by the proofs the policy allows."""
    if policy.same_base:
        distance = pointer_difference(first, second, layout, policy)
        if distance is not None:
            typ = g.value_type(first)
            assert isinstance(typ, PointerType)
            bits = layout.pointer_size_bits(typ.address_space_id)
            return first_size <= distance <= (1 << bits) - second_size
    if not policy.distinct_objects:
        return False
    a = memory_address(first, layout, policy)
    b = memory_address(second, layout, policy)
    return a is not None and b is not None and distinct_objects(a.base, b.base)


def load_unchanged_at(
    load: Operation, after: Value, layout: DataLayout, policy: DisambiguationPolicy
) -> bool:
    """Whether an ordinary load would read the same bytes at `after`.

    This proves contents, not permission to rewire state outputs. Every
    required path must reach the original input without a possible clobber.
    """
    if not unordered_load(load):
        return False
    before = optional_input_state(load)
    if before is None:
        return False
    if before is after:
        return True
    return _reaching_stores(load, after, before, layout, policy) == ()


def _reaching_stores(
    load: Operation,
    after: Value,
    before: Value | None,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> tuple[Operation, ...] | None:
    """First possible writes on every state path, or None for unknown history.

    A known `before` ends a path without a clobber. With no such frontier,
    every path must reach an ordinary store. Only proven-disjoint stores
    are crossed. Both public queries use this same bounded traversal.
    """
    pointer = load.operands[0].value
    try:
        size = layout.store_size(g.value_type(load.results[0]))
    except LayoutError:
        return None
    pending = [after]
    seen: set[Value] = set()
    stores: list[Operation] = []
    remaining = policy.state_work
    while pending:
        remaining -= 1
        if remaining < 0:
            return None
        state = pending.pop()
        if state is before or state in seen:
            continue
        seen.add(state)
        owner = state.owner
        if not isinstance(owner, Operation) or owner.block is not load.block:
            return None
        if owner.name is STATE_JOIN:
            if len(pending) + len(owner.operands) > remaining:
                return None
            pending.extend(operand.value for operand in owner.operands)
            continue
        if unordered_load(owner):
            previous = optional_input_state(owner)
            if previous is None:
                return None
            pending.append(previous)
            continue
        if owner.name is not ops.I_Store:
            return None
        props = owner.props(MemoryAccessProperties)
        if props.volatile or props.ordering is not None:
            return None
        value, destination = g.data_inputs(owner)
        try:
            written_size = layout.store_size(g.value_type(value))
        except LayoutError:
            return None
        if accesses_disjoint(pointer, size, destination, written_size, layout, policy):
            pending.append(input_state(owner))
        else:
            stores.append(owner)
    return tuple(stores)


def _forwardable_type(typ: Type) -> bool:
    if isinstance(typ, VectorType):
        if typ.scalable:
            return False
        typ = typ.element_type
    return typ in (typ_float, typ_double) or (
        isinstance(typ, IntegerType) and typ.bits in (8, 16, 32, 64)
    )


def stored_load_value(
    load: Operation, layout: DataLayout, policy: DisambiguationPolicy
) -> Value | None:
    """A same-type SSA value every required reaching store wrote, if known.

    Native byte-sized integer and float/double scalars or fixed vectors are
    supported, without byte reinterpretation or aggregate-padding reasoning.
    This is a query; ordinary load elimination remains the caller's job.
    """
    if not unordered_load(load):
        return None
    typ = g.value_type(load.results[0])
    after = optional_input_state(load)
    if after is None or not _forwardable_type(typ):
        return None
    stores = _reaching_stores(load, after, None, layout, policy)
    if not stores:
        return None
    replacement: Value | None = None
    for store in stores:
        value, destination = g.data_inputs(store)
        if (
            g.value_type(value) != typ
            or pointer_difference(load.operands[0].value, destination, layout, policy)
            != 0
            or (replacement is not None and replacement is not value)
        ):
            return None
        replacement = value
    return replacement


def pointer_difference(
    first: Value, second: Value, layout: DataLayout, policy: DisambiguationPolicy
) -> int | None:
    """Second minus first, including seeded, equal-step pointer arguments.

    Only a pair in one block is considered. Every incoming edge either proves
    the same concrete displacement or passes that pair on with equal affine
    increments. At least one concrete seed is required; no cyclic assumption
    alone proves a displacement. This is a query, not a pointer/Phi rewrite.
    """
    a = memory_address(first, layout, policy)
    b = memory_address(second, layout, policy)
    if a is None or b is None:
        return None
    known = address_difference(a, b)
    if known is not None:
        return known
    if a.bits != b.bits or a.address_space != b.address_space or a.terms != b.terms:
        return None
    first_base, second_base = a.base, b.base
    block = first_base.owner
    if (
        not isinstance(block, Block)
        or second_base.owner is not block
        or len(block.ins) > policy.argument_edges
    ):
        return None
    displacement: int | None = None
    modulus = (1 << a.bits) - 1
    for edge in block.ins:
        x = memory_address(edge.operands[first_base.number].value, layout, policy)
        y = memory_address(edge.operands[second_base.number].value, layout, policy)
        if x is None or y is None:
            return None
        delta = address_difference(x, y)
        if delta is not None:
            if displacement is not None and delta != displacement:
                return None
            displacement = delta
        elif not (
            x.base is first_base
            and y.base is second_base
            and x.terms == y.terms
            and x.offset == y.offset
        ):
            return None
    if displacement is None:
        return None
    return (displacement + b.offset - a.offset) & modulus
