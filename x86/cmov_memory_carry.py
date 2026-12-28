"""Values a loop carries through memory, for the cmov conversion's depths.

`memory_carries(order, dominators)` maps a load of an innermost loop to the
store whose value it reads one iteration later, where the selected
addresses show it; `order` is the loop's blocks, header first, as
`x86/cmov_conversion.py` visits them. The depth model then lets the load
wait for that store of the previous iteration, as it lets a header argument
wait for the value its back edge passes (doc/x86_cmov_conversion.md,
"Carried through memory").

A pair qualifies when:

- both addresses have the same base, index and scale, no segment, and the
  same symbol or stack object if any; base and index are each defined
  outside the loop or a 64-bit header argument that every back edge steps
  by the same constant (`LEA64r`, `ADD64ri32`, `SUB64ri32`). The address
  then moves by a constant per iteration, and the store's offset is the
  load's plus that step: the store of iteration i writes what the load of
  iteration i + 1 reads. A 32-bit step, which may wrap before the
  extension to the address, is not one;
- both access the same number of bytes;
- the store runs on every iteration: its block dominates every latch. The
  load may be conditional; where it runs, it reads the store;
- the store is the last one to its address in the iteration: every other
  store whose address overlaps it is in its block, to the same bytes, and
  ordered before it by state;
- no other store of the loop overlaps the load's address in the same
  iteration, which it could write before the load reads, and the store's
  own address does not: an address that does not move is read and written
  by one iteration (a carry of distance 0, not modelled);
- nothing in the loop writes memory at an address these tests cannot see:
  a call, an atomic or inline assembly removes every pair of the loop.

Stores with different bases or indices are assumed not to write the
store's bytes, as the comparison cannot tell; loads and stores further
apart than one iteration are not paired. The pairs only feed a cost model:
a wrong one makes the conversion decide badly, not the code wrong.

Stores are grouped by their terms and offsets, so the work grows with the
accesses of the loop times their sizes, not with loads times stores; the
state order is walked only for a slot stored more than once, at most once
per store.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.dominance import DominatorTree
from ir.ir import Block, Operation, Value, value_block
from mir.mioperation import IS_CALL, MI_CLOBBERS
from mir.mistate import STATE_JOIN, StateType

from .gen.instructions import I_ADD64ri32, I_SUB64ri32
from .macro_fusion import lea_step, single_address
from .operands import AddressOperand, AddressProperties, RelocationType
from .traits import HAS_SIDEEFFECTS, LOCK_PREFIX, MAY_LOAD, MAY_STORE

# Base, index, scale, symbol or stack object, relocation: what two
# addresses that differ only in their offsets share. Values and stack
# objects compare by identity, symbols by name.
type _Terms = tuple[Value | None, Value | None, int, object, RelocationType]


@dataclass(slots=True)
class _Access:
    operation: Operation = field(repr=False)
    terms: _Terms = field(repr=False)
    offset: int
    size: int


def _access(operation: Operation) -> _Access | None:
    """The memory operand of `operation`, when it has exactly one plain one
    of a whole number of bytes."""
    found = single_address(operation)
    if found is None:
        return None
    name, address = found
    if type(address) is not AddressProperties or address.segment is not None:
        return None
    size = next(
        spec.size
        for spec in operation.name.operands_results  # ty: ignore[unresolved-attribute]
        if isinstance(spec, AddressOperand) and spec.name == name
    )
    if size % 8:
        return None
    operands = operation.operands
    constant = address.address
    terms: _Terms = (
        operands[address.base].value if address.base >= 0 else None,
        operands[address.index].value if address.index >= 0 else None,
        address.scale if address.index >= 0 else 0,
        constant.symbol_or_stackaddress if constant is not None else None,
        constant.relocation if constant is not None else RelocationType.ABSOLUTE,
    )
    return _Access(operation, terms, constant.offset if constant else 0, size // 8)


def _back_edge_step(value: Value, argument: Value) -> int | None:
    """The constant `value` adds to the header argument `argument`, when it
    is a 64-bit addition of one."""
    owner = value.owner
    if not isinstance(owner, Operation):
        return None
    if (found := lea_step(owner)) is not None:
        return found[0] if found[1] is argument else None
    # A constant, an undefined value or a symbol's address reaches the
    # header without operands or with another opcode: no step.
    if owner.name is not I_ADD64ri32 and owner.name is not I_SUB64ri32:
        return None
    immediate = owner.properties.src2  # ty: ignore[unresolved-attribute]
    if owner.operands[0].value is not argument or not isinstance(immediate, int):
        return None
    return immediate if owner.name is I_ADD64ri32 else -immediate


@dataclass(slots=True)
class _Loop:
    header: Block = field(repr=False)
    blocks: set[Block] = field(repr=False)
    steps: dict[Value, int | None] = field(default_factory=dict, repr=False)
    ancestors: dict[Operation, set[Operation]] = field(default_factory=dict, repr=False)

    def step(self, value: Value | None) -> int | None:
        """How much `value` grows per iteration: 0 outside the loop, the
        constant step of a header argument, None otherwise."""
        if value is None or value_block(value) not in self.blocks:
            return 0
        if value not in self.steps:
            steps = {
                _back_edge_step(edge.operands[value.number].value, value)
                for edge in self.header.ins
                if value.owner is self.header and edge.source in self.blocks
            }
            self.steps[value] = steps.pop() if len(steps) == 1 else None
        return self.steps[value]

    def address_step(self, terms: _Terms) -> int | None:
        base, index = self.step(terms[0]), self.step(terms[1])
        if base is None or index is None:
            return None
        return base + (index << terms[2])

    def state_ancestors(self, operation: Operation) -> set[Operation]:
        """The operations of `operation`'s block that it follows by state,
        walked once per operation."""
        if operation in self.ancestors:
            return self.ancestors[operation]
        block = operation.block
        seen: set[Operation] = set()
        pending = [operation]
        while pending:
            for operand in pending.pop().operands:
                producer = operand.value.owner
                if (
                    isinstance(operand.value.type, StateType)
                    and isinstance(producer, Operation)
                    and producer.block is block
                    and producer not in seen
                ):
                    seen.add(producer)
                    pending.append(producer)
        self.ancestors[operation] = seen
        return seen


# The stores of a loop by their terms, then by offset, in block order.
type _Stores = dict[_Terms, dict[int, list[_Access]]]


def _overlapping(
    group: dict[int, list[_Access]], offset: int, size: int, widest: int
) -> list[_Access]:
    """The stores of `group` that touch one of `size` bytes at `offset`;
    none is wider than `widest`."""
    return [
        store
        for start in range(offset - widest + 1, offset + size)
        for store in group.get(start, ())
        if start + store.size > offset
    ]


def _carried_store(
    load: _Access, stores: _Stores, widest: int, loop: _Loop, every: set[Block]
) -> Operation | None:
    """The store whose value `load` reads one iteration later, if any."""
    group = stores.get(load.terms)
    if group is None:
        return None
    step = loop.address_step(load.terms)
    if not step:
        return None
    offset = load.offset + step
    candidates = [store for store in group.get(offset, ()) if store.size == load.size]
    if not candidates:
        return None
    # The last store to the address in its iteration.
    last = candidates[0]
    for store in candidates[1:]:
        if last.operation in loop.state_ancestors(store.operation):
            last = store
    if last.operation.block not in every or _overlapping(
        group, load.offset, load.size, widest
    ):
        return None
    for store in _overlapping(group, offset, last.size, widest):
        if store is not last and not (
            store.offset == offset
            and store.size == last.size
            and store.operation in loop.state_ancestors(last.operation)
        ):
            return None
    return last.operation


def _writes_unseen(operation: Operation) -> bool:
    """Whether `operation` may write memory other than through one plain
    address: a call, inline assembly, an atomic, a side effect."""
    return (
        operation.has_trait(IS_CALL)
        or operation.has_trait(MI_CLOBBERS)
        or operation.has_trait(HAS_SIDEEFFECTS)
        or operation.has_trait(LOCK_PREFIX)
        or (operation.has_trait(MAY_STORE) and _access(operation) is None)
    )


def memory_carries(
    order: list[Block], dominators: DominatorTree[Block]
) -> dict[Operation, Operation]:
    """Loads of the loop of `order` mapped to the store of the previous
    iteration whose value they read."""
    loop = _Loop(order[0], set(order))
    loads: list[_Access] = []
    stores: _Stores = {}
    widest = 0
    for block in order:
        for operation in block.operations:
            if operation.name is STATE_JOIN:
                continue
            if _writes_unseen(operation):
                return {}
            if not (operation.has_trait(MAY_LOAD) or operation.has_trait(MAY_STORE)):
                continue
            access = _access(operation)
            if access is None:
                continue
            if operation.has_trait(MAY_STORE):
                group = stores.setdefault(access.terms, {})
                group.setdefault(access.offset, []).append(access)
                widest = max(widest, access.size)
            if operation.has_trait(MAY_LOAD):
                loads.append(access)
    if not stores or not loads:
        return {}
    latches = [edge.source for edge in loop.header.ins if edge.source in loop.blocks]
    every = {
        block
        for block in order
        if all(dominators.dominates(block, latch) for latch in latches)
    }
    carries: dict[Operation, Operation] = {}
    for load in loads:
        store = _carried_store(load, stores, widest, loop, every)
        if store is not None:
            carries[load.operation] = store
    return carries
