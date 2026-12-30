"""Let loads read at an earlier state where no store between writes their
bytes (doc/memory_disambiguation.md, "Raising loads").

`raise_load_states(function, policy)` changes only state edges: an
ordinary load (neither volatile nor atomic) whose input state follows
stores that cannot write its bytes, and above them an ordinary load of
the same size at the next or previous address of the same base, reads at
that neighbour's state, so that the two may become one access; what read
its output state reads that output joined with the old input. Each load
joins one neighbour, as a pair would; an unpaired load can also release two
neighbouring stores by reading at the first store's input state. Without
such a pair, loads would gather before their readers wherever
the scheduler does not weigh pressure.
Only joins, ordinary loads and ordinary stores proven disjoint by
`accesses_disjoint()` are crossed; calls, fences, atomic and volatile
accesses, lifetime markers, inline assembly and every other effect stop
the walk, which stays within the block and within `RAISE_WORK` states per
load. The scheduler decides where the load goes. The pass is target
neutral; AArch64 runs it so that neighbours can become load or store pairs.
"""

from __future__ import annotations

import heapq

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import MemoryAccessProperties
from isel.memory_disambiguate import (
    DisambiguationPolicy,
    accesses_disjoint,
    memory_address,
)
from isel.unread_loads import unordered_load
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.gep import signed_index
from llvm_ir.globals import GlobalValue
from llvm_ir.identity import identity_key
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction
from mir.mistate import (
    STATE_JOIN,
    input_state,
    join_states,
    optional_input_state,
    state_operand,
    state_result,
    type_state,
)

# States one load's walk may visit.
RAISE_WORK = 64


def raise_load_states(function: MIFunction, policy: DisambiguationPolicy) -> bool:
    """Raise every ordinary load of `function`; return whether any moved."""
    layout = function.data_layout
    sort_into_definition_order(function.blocks)
    changed = False
    for block in function.blocks:
        changed |= _raise_block(block, layout, policy)
    return changed


def _raise_block(
    block: Block, layout: DataLayout, policy: DisambiguationPolicy
) -> bool:
    ranks = _ranks(block)
    loads = [op for op in block.operations if unordered_load(op)]
    places = _places(loads, layout, policy)
    # Loads with a partner already: each joins one, as a pair would.
    partnered: set[Operation] = set()
    changed = False
    for load in loads:
        old = optional_input_state(load)
        place = places.get(load)
        if old is None or place is None or load in partnered:
            continue
        group, offset, size = place
        wanted: dict[Value, Operation] = {}
        for delta in (-size, size):
            for other in group.get((offset + delta, size), ()):
                if other not in partnered:
                    wanted.setdefault(input_state(other), other)
        if old in wanted:
            partnered.update((load, wanted[old]))
            continue
        target = _earliest(load, old, set(wanted), ranks, layout, policy)
        if target is not None:
            partnered.update((load, wanted[target]))
        else:
            target = _between_stores(load, old, size, layout, policy)
            if target is None:
                continue
        output = state_result(load)
        readers = list(output.uses)
        state_operand(load).set(target)
        joined = join_states(block, (output, old))
        # Everything that waited for the load also waits for what it
        # waited for before.
        for use in readers:
            use.set(joined)
        ranks[joined] = ranks[output] + 0.5
        changed = True
    return changed


def _between_stores(
    load: Operation,
    old: Value,
    size: int,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> Value | None:
    """Release two adjacent stores with just this load between them."""
    first = old.owner
    if (
        not isinstance(first, Operation)
        or first.name is not ops.I_Store
        or first.block is not load.block
    ):
        return None
    readers = state_result(load).uses
    if len(readers) != 1:
        return None
    (reader,) = readers
    if not isinstance(reader, OpOperand):
        return None
    last = reader.owner
    if last.name is not ops.I_Store or last.block is not load.block:
        return None
    props = last.props(MemoryAccessProperties)
    if props.volatile or props.ordering is not None:
        return None
    try:
        width = g.memory_access_size(first, layout)
        if width not in (4, 8) or width != g.memory_access_size(last, layout):
            return None
    except LayoutError:
        return None
    a = memory_address(first.operands[1].value, layout, policy)
    b = memory_address(last.operands[1].value, layout, policy)
    if (
        a is None
        or b is None
        or a.base is not b.base
        or a.bits != b.bits
        or a.address_space != b.address_space
        or a.terms != b.terms
    ):
        return None
    x = signed_index(a.offset, a.bits)
    y = signed_index(b.offset, b.bits)
    # The lower address must fit a signed seven-bit scaled displacement.
    lo = min(x, y)
    if abs(x - y) != width or lo % width or not -64 <= lo // width <= 63:
        return None
    if not _store_elsewhere(
        first,
        load.operands[0].value,
        size,
        load.props(MemoryAccessProperties),
        layout,
        policy,
    ):
        return None
    return input_state(first)


def _earliest(
    load: Operation,
    old: Value,
    wanted: set[Value],
    ranks: dict[Value, float],
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> Value | None:
    """The earliest state of `wanted` above `old` that every path from
    `old` meets, crossing only what cannot write the load's bytes, or
    None."""
    pointer = load.operands[0].value
    try:
        size = g.memory_access_size(load, layout)
    except LayoutError:
        return None
    props = load.props(MemoryAccessProperties)
    block = load.block
    # The latest state first: a cut is found where one state is left.
    frontier: list[tuple[float, int, Value]] = [(-ranks.get(old, 0), 0, old)]
    queued = {old}
    best: Value | None = None
    work = RAISE_WORK
    tie = 1
    while frontier:
        if len(frontier) == 1 and frontier[0][2] in wanted:
            best = frontier[0][2]
        work -= 1
        if work < 0:
            break
        _, _, state = heapq.heappop(frontier)
        owner = state.owner
        if not isinstance(owner, Operation) or owner.block is not block:
            break
        if owner.name is STATE_JOIN:
            earlier = [operand.value for operand in owner.operands]
        elif unordered_load(owner) or _store_elsewhere(
            owner, pointer, size, props, layout, policy
        ):
            earlier = [input_state(owner)]
        else:
            break
        for value in earlier:
            if value not in queued:
                queued.add(value)
                heapq.heappush(frontier, (-ranks.get(value, 0), tie, value))
                tie += 1
    return best


def _store_elsewhere(
    store: Operation,
    pointer: Value,
    size: int,
    props: MemoryAccessProperties,
    layout: DataLayout,
    policy: DisambiguationPolicy,
) -> bool:
    if store.name is not ops.I_Store:
        return False
    store_props = store.props(MemoryAccessProperties)
    if store_props.volatile or store_props.ordering is not None:
        return False
    try:
        written = g.memory_access_size(store, layout)
    except LayoutError:
        return False
    return accesses_disjoint(
        pointer,
        size,
        store.operands[1].value,
        written,
        layout,
        policy,
        props,
        store_props,
    )


type _Group = dict[tuple[int, int], list[Operation]]


def _places(
    loads: list[Operation], layout: DataLayout, policy: DisambiguationPolicy
) -> dict[Operation, tuple[_Group, int, int]]:
    """Each load's group of loads off the same base and terms, by offset
    and size, with its own offset and size."""
    groups: dict[tuple[object, ...], _Group] = {}
    places: dict[Operation, tuple[_Group, int, int]] = {}
    for load in loads:
        address = memory_address(load.operands[0].value, layout, policy)
        if address is None:
            continue
        try:
            size = g.memory_access_size(load, layout)
        except LayoutError:
            continue
        payload = g.payload(address.base)
        base = payload if isinstance(payload, GlobalValue) else address.base
        key = (
            identity_key(base),
            address.bits,
            address.address_space,
            frozenset(address.terms.items()),
        )
        group = groups.setdefault(key, {})
        group.setdefault((address.offset, size), []).append(load)
        places[load] = (group, address.offset, size)
    return places


def _ranks(block: Block) -> dict[Value, float]:
    """A state's rank exceeds those of all states it comes after."""
    ranks: dict[Value, float] = {}
    for operation in block.operations:
        inputs = [o.value for o in operation.operands if o.value.type is type_state]
        rank = 1 + max((ranks.get(state, 0) for state in inputs), default=0)
        for result in operation.results:
            if result.type is type_state:
                ranks[result] = rank
    return ranks
