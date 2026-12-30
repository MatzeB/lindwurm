"""Bounded byte-address and read-preservation queries in unscheduled generic MIR.

An address is one pointer base plus same-width affine integer terms and a
modular displacement. PtrAdd, scalar GEP with pointer-width indices,
Add/Sub, constant Mul/Shl and constants are opened; other values remain
opaque identity terms. Distinct copies of
one GlobalValue share a base. Narrow pointer-index arithmetic stays opaque.

accesses_disjoint() is the one alias query: two byte ranges are disjoint
when the same base gives them a known distance that keeps them apart, or
when their bases are different objects in LLVM's sense (BasicAA's
isIdentifiedObject): allocas, globals other than aliases, results of
`noalias` calls and `noalias` or `byval` arguments of the function, also
through block arguments and selects whose every input is based on the
same one (doc/memory_disambiguation.md). Each
of these cannot be reached from another, and none of the function's own
objects can be reached from a plain argument. No object bounds or capture
facts are used. LLVM's alias metadata on the two accesses, `!tbaa` and
the scope lists (llvm_ir/alias_metadata.py), is a third proof. Anything
else may alias.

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

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties, MemoryAccessProperties
from isel.unread_loads import unordered_load
from llvm_ir.alias_metadata import scopes_disjoint, tbaa_disjoint
from llvm_ir.attributes import Attribute
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.gep import decompose_gep
from llvm_ir.globals import GlobalAlias, GlobalValue, GlobalVariable
from llvm_ir.intrinsics import function_attributes, intrinsic_attributes
from llvm_ir.memory_effects import (
    LOCATIONS,
    UNKNOWN_EFFECTS,
    MemoryEffects,
    ModRef,
    argument_mod_ref,
    memory_effects,
)
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mifunction import MIFunction, is_abnormal_entry, is_landing_pad
from mir.mistate import STATE_JOIN, input_state, optional_input_state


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
    # Calls whose memory attributes keep them off the bytes (call_may_modify()).
    calls: bool = True
    # LLVM's type-based alias metadata, `!tbaa`.
    tbaa: bool = True
    # LLVM's scoped alias metadata, `!alias.scope` and `!noalias`.
    scopes: bool = True
    # The size of the C `int` errno is: no wider access can be errno.
    errno_bytes: int = 4
    # Values memory_address() may open for one pointer.
    address_work: int = 64
    # State references one walk over the state graph may visit, duplicate
    # join edges included.
    state_work: int = 64
    # Incoming edges pointer_difference() compares for two block arguments.
    argument_edges: int = 32
    # Values/uses each dependency or destination-frontier walk of a load's
    # move may visit.
    move_work: int = 256


DEFAULT_DISAMBIGUATION = DisambiguationPolicy()

# Named sets of proofs, for drivers that compare what each contributes.
DISAMBIGUATION_CHOICES = {
    "all": DEFAULT_DISAMBIGUATION,
    "no-calls": DisambiguationPolicy(calls=False),
    "no-metadata": DisambiguationPolicy(tbaa=False, scopes=False),
    "same-base": DisambiguationPolicy(
        distinct_objects=False, calls=False, tbaa=False, scopes=False
    ),
    "objects": DisambiguationPolicy(
        same_base=False, calls=False, tbaa=False, scopes=False
    ),
    "metadata": DisambiguationPolicy(
        same_base=False, distinct_objects=False, calls=False
    ),
    "none": DisambiguationPolicy(
        same_base=False, distinct_objects=False, calls=False, tbaa=False, scopes=False
    ),
}


@dataclass(slots=True)
class MemoryAddress:
    base: Value = field(repr=False)
    bits: int
    address_space: int
    offset: int = 0
    terms: dict[Value, int] = field(default_factory=dict, repr=False)


def _index_terms(
    address: MemoryAddress, value: Value, budget: int, scale: int = 1
) -> int | None:
    pending = [(value, scale)]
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
    while g.matches(address.base, I_PtrAdd, ops.I_GetElementPtr):
        operation = g.operation(address.base)
        if budget < len(operation.operands):
            return None
        if operation.name is I_PtrAdd:
            base, index = g.data_inputs(operation)
            terms = [(index, 1)]
        else:
            gep = g.gep_of(operation)
            try:
                plan = decompose_gep(gep, layout)
            except LayoutError:
                break
            terms = [
                (
                    operation.operands[
                        next(
                            i
                            for i, operand in enumerate(gep.operands)
                            if operand is index
                        )
                    ].value,
                    stride,
                )
                for index, stride in plan.terms
            ]
            # A narrow index wraps before being added to the pointer. Leave
            # the entire GEP opaque rather than treating it as pointer-width.
            if any(g.value_type(index) != IntegerType(bits) for index, _ in terms):
                break
            address.offset += plan.constant
            base = operation.operands[0].value
        budget -= 1
        for index, stride in terms:
            remaining = _index_terms(address, index, budget, stride)
            if remaining is None:
                return None
            budget = remaining
        if budget < 0:
            return None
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
    """LLVM's `isNoAliasCall()`: a call or invoke whose result is
    `noalias`, such as `operator new[]` invoked where cleanups follow."""
    if operation.name not in (ops.I_Call, ops.I_Invoke, ops.I_BuiltinCall):
        return False
    props = g.call_properties(operation)
    attributes = [*props.return_attributes, *props.callee_return_attributes]
    if operation.name in (ops.I_Call, ops.I_Invoke):
        target = g.payload(operation.operands[0].value)
        if isinstance(target, Function):
            attributes.extend(target.return_attributes)
    return any(a.name == "noalias" and not a.is_string for a in attributes)


def underlying_object(base: Value) -> tuple[int, object] | None:
    """The kind and identity of the object an address base points into, if
    LLVM's alias rules name one; None for a pointer from anywhere.

    A block argument or select names the object its every input is based
    on (_joined_object()). The identity says which object, never which
    address: an allocation in a loop names one object for every round, so
    two of its pointers may point into different blocks or the same one,
    and only different identities prove anything."""
    found = _direct_object(base)
    if found is None and _joins(base):
        return _joined_object(base)
    return found


# Values one walk through block arguments and selects may visit.
_OBJECT_WORK = 32


def _joins(value: Value) -> bool:
    """A block argument fed by edges, or a select."""
    owner = value.owner
    if isinstance(owner, Block):
        return bool(owner.ins)
    return isinstance(owner, Operation) and owner.name is ops.I_Select


def _joined_object(value: Value) -> tuple[int, object] | None:
    """The object every input of a block argument or select is based on,
    following byte offsets, further arguments and selects, LLVM's "based
    on" through phis: inputs that lead back to a visited argument add
    nothing, and at least one must name an object. Landing pads and
    abnormal entries get values from the runtime. Their incoming operands
    cannot establish an object identity."""
    found: tuple[int, object] | None = None
    pending = [value]
    seen = {value}
    work = _OBJECT_WORK
    while pending:
        work -= 1
        if work < 0:
            return None
        value = pending.pop()
        while g.matches(value, I_PtrAdd, ops.I_GetElementPtr):
            value = g.operation(value).operands[0].value
        owner = value.owner
        if isinstance(owner, Block) and owner.ins:
            if is_landing_pad(owner) or is_abnormal_entry(owner):
                return None
            inputs = [edge.operands[value.number].value for edge in owner.ins]
        elif isinstance(owner, Operation) and owner.name is ops.I_Select:
            inputs = [owner.operands[1].value, owner.operands[2].value]
        else:
            seed = _direct_object(value)
            if seed is None or (
                found is not None and (seed[0] != found[0] or seed[1] is not found[1])
            ):
                return None
            found = seed
            continue
        for input in inputs:
            if input not in seen:
                seen.add(input)
                pending.append(input)
    return found


def _direct_object(base: Value) -> tuple[int, object] | None:
    """The object `base` itself names: no walk through joins."""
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
    first_access: MemoryAccessProperties | None = None,
    second_access: MemoryAccessProperties | None = None,
) -> bool:
    """Whether accesses of these sizes at two pointers never share a byte,
    by the proofs the policy allows. The accesses' properties carry LLVM's
    alias metadata, where the caller has them."""
    if policy.same_base:
        distance = pointer_difference(first, second, layout, policy)
        if distance is not None:
            typ = g.value_type(first)
            assert isinstance(typ, PointerType)
            bits = layout.pointer_size_bits(typ.address_space_id)
            return first_size <= distance <= (1 << bits) - second_size
    if (
        first_access is not None
        and second_access is not None
        and _metadata_disjoint(first_access, second_access, policy)
    ):
        return True
    if not policy.distinct_objects:
        return False
    a = memory_address(first, layout, policy)
    b = memory_address(second, layout, policy)
    if a is None or b is None:
        return False
    # BasicAA's isBaseOfObject: a noalias pointer can be an interior
    # address. Only a variable or an alloca starts at byte zero.
    for address, size, other in (
        (a, first_size, second_access),
        (b, second_size, first_access),
    ):
        if (
            other is not None
            and 0 < size <= other.min_object_offset - address.offset
            and not address.terms
            and address.address_space == 0
            and (
                address.base.owner.name is ops.I_Alloca
                or isinstance(g.payload(address.base), GlobalVariable)
            )
        ):
            return True
    return distinct_objects(a.base, b.base)


def _metadata_disjoint(
    first: MemoryAccessProperties,
    second: MemoryAccessProperties,
    policy: DisambiguationPolicy,
) -> bool:
    if (
        policy.tbaa
        and first.tbaa is not None
        and second.tbaa is not None
        and tbaa_disjoint(first.tbaa, second.tbaa)
    ):
        return True
    return policy.scopes and scopes_disjoint(
        first.alias_scopes,
        first.noalias_scopes,
        second.alias_scopes,
        second.noalias_scopes,
    )


_CALLS = (ops.I_Call, ops.I_BuiltinCall)


def _callee_attributes(call: Operation) -> tuple[Attribute, ...] | None:
    """The callee's function attributes, or None for an unknown callee."""
    if call.name is ops.I_BuiltinCall:
        name = call.props(BuiltinCallProperties).callee_name
        return intrinsic_attributes(name)
    target = g.payload(call.operands[0].value)
    return function_attributes(target) if isinstance(target, Function) else None


def call_effects(call: Operation) -> MemoryEffects:
    """What the call may do to memory: its call site's attributes with its
    callee's. Operand bundles may add effects, so a call with any is
    unknown."""
    props = g.call_properties(call)
    if props.bundles:
        return UNKNOWN_EFFECTS
    effects = memory_effects(props.attributes)
    callee = _callee_attributes(call)
    if callee is not None:
        effects = effects.intersect(memory_effects(callee))
    return effects


def _argument_mod_ref(call: Operation, index: int) -> ModRef:
    props = g.call_properties(call)
    kind = ModRef.MODREF
    for attributes in (props.argument_attributes, props.callee_argument_attributes):
        if index < len(attributes):
            kind &= argument_mod_ref(attributes[index])
    if call.name is ops.I_Call:
        target = g.payload(call.operands[0].value)
        if isinstance(target, Function) and index < len(target.arguments):
            kind &= argument_mod_ref(target.arguments[index].attributes)
    return kind


_ESCAPE_WORK = 64


def never_escapes(base: Value) -> bool:
    """Whether the pointer is only ever an address of loads and stores, so
    no other code can reach its object through it."""
    pending = [base]
    seen: set[Value] = set()
    remaining = _ESCAPE_WORK
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        for use in value.uses:
            remaining -= 1
            if remaining < 0:
                return False
            if not isinstance(use, OpOperand):
                return False
            owner = use.owner
            if owner.name is ops.I_Load and use.number == 0:
                continue
            if owner.name is ops.I_Store and use.number == 1:
                continue
            if owner.name is I_PtrAdd and use.number == 0:
                pending.append(owner.results[0])
                continue
            return False
    return True


def _may_be_errno(base: Value, size: int, policy: DisambiguationPolicy) -> bool:
    """Whether the bytes may be errno, by LLVM's BasicAAResult::aliasErrno():
    errno is an `int`, so a wider access is not errno, and neither is an
    object the function itself owns."""
    return size <= policy.errno_bytes and not _local_object(base)


def call_may_modify(
    call: Operation,
    pointer: Value,
    size: int,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> bool:
    """Whether the call may write some of the `size` bytes at `pointer`, as
    LLVM's AAResults::getModRefInfo() asks of a call's memory effects.

    `inaccessiblemem` and the target locations are no memory the program
    names. `argmem` is reached only through pointer arguments the callee
    may write through, none of which may point into the bytes' object.
    `errnomem` is no access wider than an `int` and no object the function
    owns. And
    `other` cannot reach an object whose address never escapes. Stack
    restoration is a barrier regardless of mod/ref: a read can lose its
    storage. A second return of a returns-twice call needs no rule: the
    state its arrival takes joins those of the calls that may jump there
    (doc/returns_twice.md)."""
    if not policy.calls:
        return True
    if call.name is ops.I_BuiltinCall and call.props(
        BuiltinCallProperties
    ).callee_name.startswith("llvm.stackrestore"):
        return True
    effects = call_effects(call)
    if not effects.writes():
        return False
    address = memory_address(pointer, layout, policy)
    if address is None:
        return True
    base = address.base
    for location, kind in zip(LOCATIONS, effects.kinds, strict=True):
        if not kind & ModRef.MOD or location in (
            "inaccessiblemem",
            "target_mem0",
            "target_mem1",
        ):
            continue
        if location == "argmem":
            if _argument_reaches(call, base, layout, policy):
                return True
        elif location == "errnomem":
            if _may_be_errno(base, size, policy):
                return True
        elif not _unescaped_local(base):
            return True
    return False


def _unescaped_local(base: Value) -> bool:
    """Whether `base` is an object of the function's own whose address
    goes nowhere else. Only the object's own value qualifies: a block
    argument that carries it shows none of the object's other uses."""
    found = _direct_object(base)
    return found is not None and found[0] == _LOCAL and never_escapes(base)


def _local_object(base: Value) -> bool:
    found = underlying_object(base)
    return found is not None and found[0] == _LOCAL


def _argument_reaches(
    call: Operation, base: Value, layout: DataLayout, policy: DisambiguationPolicy
) -> bool:
    """Whether a pointer argument the callee may write through may point
    into the object of `base`."""
    for index, argument in enumerate(g.call_arguments(call)):
        typ = g.value_type(argument)
        if isinstance(typ, VectorType) and isinstance(typ.element_type, PointerType):
            return True
        if not isinstance(typ, PointerType):
            continue
        if not _argument_mod_ref(call, index) & ModRef.MOD:
            continue
        address = memory_address(argument, layout, policy)
        if (
            address is None
            or not policy.distinct_objects
            or not distinct_objects(address.base, base)
        ):
            return True
    return False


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
        size = g.memory_access_size(load, layout)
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
        if owner.name in _CALLS:
            previous = optional_input_state(owner)
            if previous is None or call_may_modify(
                owner, pointer, size, layout, policy
            ):
                return None
            pending.append(previous)
            continue
        if owner.name is not ops.I_Store:
            return None
        props = owner.props(MemoryAccessProperties)
        if props.volatile or props.ordering is not None:
            return None
        destination = owner.operands[1].value
        try:
            written_size = g.memory_access_size(owner, layout)
        except LayoutError:
            return None
        if accesses_disjoint(
            pointer,
            size,
            destination,
            written_size,
            layout,
            policy,
            load.props(MemoryAccessProperties),
            props,
        ):
            pending.append(input_state(owner))
        else:
            stores.append(owner)
    return tuple(stores)


def stored_ranges(
    pointer: Value,
    size: int,
    state: Value,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> list[tuple[int, int]]:
    """Byte ranges `(start, end)`, relative to `pointer` and clipped to
    `[0, size)`, that ordinary stores of `state`'s block write last before
    it, one range per store and contiguous run of its bytes, in order.

    The walk goes back from `state` over reads, joins, disjoint stores and
    calls that cannot write the bytes, and records the bytes of each store
    at a known distance that no store found before (a younger one, on a
    linear chain) wrote. Unlike `_reaching_stores()` it does not
    stop at the first such store, as an earlier one may write other bytes,
    and an effect it cannot see past ends only its own path: the result is
    the stores it found, never a proof that no other write happened.
    """
    block = state.owner.block if isinstance(state.owner, Operation) else None
    pending = [state]
    seen: set[Value] = set()
    ranges: list[tuple[int, int, Operation]] = []
    covered = [False] * size
    remaining = policy.state_work
    while pending and remaining > 0:
        remaining -= 1
        current = pending.pop()
        if current in seen:
            continue
        seen.add(current)
        owner = current.owner
        if not isinstance(owner, Operation) or owner.block is not block:
            continue
        if owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in owner.operands)
            continue
        previous = optional_input_state(owner)
        if previous is None:
            continue
        if unordered_load(owner):
            pending.append(previous)
            continue
        if owner.name in _CALLS:
            if not call_may_modify(owner, pointer, size, layout, policy):
                pending.append(previous)
            continue
        if owner.name is not ops.I_Store:
            continue
        props = owner.props(MemoryAccessProperties)
        if props.volatile or props.ordering is not None:
            continue
        destination = owner.operands[1].value
        try:
            written = g.memory_access_size(owner, layout)
        except LayoutError:
            continue
        distance = pointer_difference(pointer, destination, layout, policy)
        if distance is not None:
            typ = g.value_type(pointer)
            assert isinstance(typ, PointerType)
            bits = layout.pointer_size_bits(typ.address_space_id)
            if distance >= 1 << (bits - 1):
                distance -= 1 << bits
            # Only the youngest store of a byte matters: an older one
            # shows only where no store found before covers it.
            start = max(distance, 0)
            for byte in range(start, min(distance + written, size)):
                if not covered[byte]:
                    covered[byte] = True
                    if ranges and ranges[-1][1] == byte and ranges[-1][2] is owner:
                        ranges[-1] = (ranges[-1][0], byte + 1, owner)
                    else:
                        ranges.append((byte, byte + 1, owner))
            if all(covered):
                break
            pending.append(previous)
        elif accesses_disjoint(
            pointer, size, destination, written, layout, policy, None, props
        ):
            pending.append(previous)
    return sorted((start, end) for start, end, _ in ranges)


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
    if not unordered_load(load) or load.props(ops.LoadProperties).extension is not None:
        return None
    typ = g.value_type(load.results[0])
    after = optional_input_state(load)
    if after is None or not _forwardable_type(typ):
        return None
    size = layout.store_size(typ)
    if g.memory_access_size(load, layout) != size:
        return None
    stores = _reaching_stores(load, after, None, layout, policy)
    if not stores:
        return None
    replacement: Value | None = None
    for store in stores:
        value, destination = g.data_inputs(store)
        if (
            g.value_type(value) != typ
            or g.memory_access_size(store, layout) != size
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
