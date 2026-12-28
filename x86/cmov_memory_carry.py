"""Values a loop carries through memory, for the cmov conversion's depths.

`memory_carries(order)` maps a load of an innermost loop to the store whose
value it reads one iteration later, where the selected addresses show it;
`order` is the loop's blocks, header first, as `x86/cmov_conversion.py`
visits them. The depth model then lets the load wait for that store of the
previous iteration, as it lets a header argument wait for the value its back
edge passes (doc/x86_cmov_conversion.md, "Carried through memory").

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
- the store runs on every iteration: its block lies on every path from the
  header to a latch. The load may be conditional; where it runs, it reads
  the store;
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
"""

from __future__ import annotations

from dataclasses import dataclass, field, fields

from ir.ir import Block, Operation, Value, value_block
from mir.mioperation import IS_CALL, MI_CLOBBERS, MIOperationName
from mir.mistate import STATE_JOIN, StateType

from .gen.instructions import I_ADD64ri32, I_LEA64r, I_SUB64ri32
from .operands import AddressOperand, AddressProperties, RelocationType
from .traits import HAS_SIDEEFFECTS, LOCK_PREFIX, MAY_LOAD, MAY_STORE


@dataclass(slots=True)
class _Access:
    """One memory operand: `base + (index << scale) + offset`, plus the
    symbol or stack object of `anchor`, over `size` bytes."""

    operation: Operation = field(repr=False)
    base: Value | None = field(repr=False)
    index: Value | None = field(repr=False)
    scale: int
    anchor: object = field(repr=False)
    relocation: RelocationType
    offset: int
    size: int


def _access(operation: Operation) -> _Access | None:
    """The memory operand of `operation`, when it has exactly one plain one
    of a known size."""
    name = operation.name
    properties = operation.properties
    if not isinstance(name, MIOperationName):
        return None
    found: list[tuple[str, AddressProperties]] = [
        (item.name, address)
        for item in fields(properties)  # ty: ignore[invalid-argument-type]
        if isinstance(address := getattr(properties, item.name), AddressProperties)
    ]
    if len(found) != 1:
        return None
    field_name, address = found[0]
    if type(address) is not AddressProperties or address.segment is not None:
        return None
    sizes = [
        spec.size
        for spec in name.operands_results
        if isinstance(spec, AddressOperand) and spec.name == field_name
    ]
    if len(sizes) != 1 or sizes[0] % 8:
        return None
    constant = address.address
    return _Access(
        operation,
        operation.operands[address.base].value if address.base >= 0 else None,
        operation.operands[address.index].value if address.index >= 0 else None,
        address.scale if address.index >= 0 else 0,
        constant.symbol_or_stackaddress if constant is not None else None,
        constant.relocation if constant is not None else RelocationType.ABSOLUTE,
        constant.offset if constant is not None else 0,
        sizes[0] // 8,
    )


def _same_terms(first: _Access, second: _Access) -> bool:
    """Whether the two addresses differ only in their offsets."""
    if first.anchor is not second.anchor and not (
        isinstance(first.anchor, str) and first.anchor == second.anchor
    ):
        return False
    return (
        first.base is second.base
        and first.index is second.index
        and first.scale == second.scale
        and first.relocation is second.relocation
    )


def _overlap(first: _Access, second: _Access) -> bool:
    """Whether two accesses with the same terms touch a common byte."""
    return (
        first.offset < second.offset + second.size
        and second.offset < first.offset + first.size
    )


def _back_edge_step(value: Value, argument: Value) -> int | None:
    """The constant `value` adds to the header argument `argument`, when it
    is a 64-bit addition of one."""
    owner = value.owner
    if not isinstance(owner, Operation) or owner.operands[0].value is not argument:
        return None
    if owner.name is I_LEA64r:
        address = owner.properties.src  # ty: ignore[unresolved-attribute]
        constant = address.address
        if (
            address.base != 0
            or address.index >= 0
            or address.segment is not None
            or (constant is not None and constant.symbol_or_stackaddress is not None)
        ):
            return None
        return constant.offset if constant is not None else 0
    if owner.name is I_ADD64ri32 or owner.name is I_SUB64ri32:
        immediate = owner.properties.src2  # ty: ignore[unresolved-attribute]
        if not isinstance(immediate, int):
            return None
        return immediate if owner.name is I_ADD64ri32 else -immediate
    return None


@dataclass(slots=True)
class _Loop:
    header: Block = field(repr=False)
    blocks: set[Block] = field(repr=False)
    steps: dict[Value, int | None] = field(default_factory=dict, repr=False)

    def step(self, value: Value | None) -> int | None:
        """How much `value` grows per iteration: 0 outside the loop, the
        constant step of a header argument, None otherwise."""
        if value is None:
            return 0
        if value in self.steps:
            return self.steps[value]
        step: int | None = None
        if value_block(value) not in self.blocks:
            step = 0
        elif value.owner is self.header:
            steps = {
                _back_edge_step(edge.operands[value.number].value, value)
                for edge in self.header.ins
                if edge.source in self.blocks
            }
            if len(steps) == 1:
                step = steps.pop()
        self.steps[value] = step
        return step

    def address_step(self, access: _Access) -> int | None:
        base, index = self.step(access.base), self.step(access.index)
        if base is None or index is None:
            return None
        return base + (index << access.scale)


def _every_iteration(order: list[Block]) -> set[Block]:
    """The blocks on every path from the header to a latch."""
    header = order[0]
    members = set(order)
    on_path: dict[Block, set[Block]] = {}
    for block in order:
        predecessors = [
            on_path[edge.source]
            for edge in block.ins
            if edge.source in on_path and block is not header
        ]
        common = set.intersection(*predecessors) if predecessors else set()
        on_path[block] = common | {block}
    latches = [edge.source for edge in header.ins if edge.source in members]
    if not latches:
        return set()
    return set.intersection(*(on_path[latch] for latch in latches))


def _state_ancestors(operation: Operation) -> set[Operation]:
    """The operations of `operation`'s block that it follows by state."""
    block = operation.block
    seen: set[Operation] = set()
    pending = [operation]
    while pending:
        current = pending.pop()
        for operand in current.operands:
            producer = operand.value.owner
            if (
                isinstance(operand.value.type, StateType)
                and isinstance(producer, Operation)
                and producer.block is block
                and producer not in seen
            ):
                seen.add(producer)
                pending.append(producer)
    return seen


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


def _carried_store(
    load: _Access, stores: list[_Access], loop: _Loop, every: set[Block]
) -> Operation | None:
    """The store whose value `load` reads one iteration later, if any."""
    step = loop.address_step(load)
    if not step:
        return None
    candidates = [
        store
        for store in stores
        if _same_terms(store, load)
        and store.size == load.size
        and store.offset == load.offset + step
    ]
    if not candidates:
        return None
    # The last store to the address in its iteration.
    last = candidates[0]
    for store in candidates[1:]:
        if last.operation in _state_ancestors(store.operation):
            last = store
    if last.operation.block not in every or _overlap(last, load):
        return None
    ancestors = _state_ancestors(last.operation)
    for store in stores:
        if store is last or not _same_terms(store, load):
            continue
        if _overlap(store, load):
            return None
        if _overlap(store, last) and not (
            store.offset == last.offset
            and store.size == last.size
            and store.operation in ancestors
        ):
            return None
    return last.operation


def memory_carries(order: list[Block]) -> dict[Operation, Operation]:
    """Loads of the loop of `order` mapped to the store of the previous
    iteration whose value they read."""
    loop = _Loop(order[0], set(order))
    loads: list[_Access] = []
    stores: list[_Access] = []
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
                stores.append(access)
            if operation.has_trait(MAY_LOAD):
                loads.append(access)
    if not stores or not loads:
        return {}
    every = _every_iteration(order)
    carries: dict[Operation, Operation] = {}
    for load in loads:
        store = _carried_store(load, stores, loop, every)
        if store is not None:
            carries[load.operation] = store
    return carries
