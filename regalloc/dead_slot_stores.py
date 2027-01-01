"""Remove spill stores whose slot nothing reads before it is written again.

`remove_dead_slot_stores()` runs on allocated MIR, once every store, reload,
folded read and edge transfer is in place. Liveness of the allocator's slots,
one bit per slot, runs backwards over the blocks: any access to a slot that
the target does not classify as a store into it (`SlotStore`,
`SlotConstant`) reads it, a folded memory form or a trap's metadata
included, and a store of the slot's width writes all of it. A store after
which its slot is dead goes, whoever placed it: deferred spill placement,
edge reconciliation or a parked value of an edge cycle. The edges are those
of the CFG, landing pads, asm goto targets and the abnormal edges of
returns-twice calls among them.

Slots whose address something takes, whose lifetime something marks, or
which are accessed at more than one width or register size are left alone.
See doc/regalloc_spills.md, "Dead stores into a slot".
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Iterable

from graph.dfs import postorder
from ir.ir import Block, Operation, successor_blocks
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mistack import StackObject
from mir.mistate import StateType

from .check import SlotConstant, SlotLoad, SlotStore, Transfer
from .filled_stores import register_units_of
from .frame_layout import Reference


def remove_dead_slot_stores(
    function: MIFunction,
    slots: Collection[StackObject],
    classify: Callable[[Operation], Transfer | None],
    references: Iterable[tuple[Operation, StackObject, Reference]],
) -> int:
    """Remove the stores into `slots` after which no path reads the slot
    before the next store into it; return how many went.

    `slots` are private to the allocator, `classify` recognizes the stores
    into them, and `references` lists every access to a stack object in
    program order, as frame layout takes them (regalloc/frame_layout.py).
    """
    excluded: set[StackObject] = set()
    shapes: dict[StackObject, tuple[int | None, int]] = {}
    # Per access: the operation, its slot, whether it writes all of it.
    accesses: list[tuple[Operation, StackObject, bool]] = []
    for operation, slot, kind in references:
        if slot not in slots or slot in excluded:
            continue
        if kind is not Reference.ACCESS:
            excluded.add(slot)
            continue
        transfer = classify(operation)
        if not isinstance(transfer, (SlotStore, SlotLoad, SlotConstant)) or (
            transfer.slot is not slot
        ):
            accesses.append((operation, slot, False))
            continue
        accesses.append((operation, slot, not isinstance(transfer, SlotLoad)))
        if isinstance(transfer, SlotConstant):
            # A constant has no register; it agrees with any size.
            units = 0
        elif isinstance(transfer, SlotStore):
            units = register_units_of(operation.operands[transfer.operand].value)
        else:
            units = register_units_of(operation.results[transfer.result])
        bits, known = shapes.setdefault(slot, (transfer.bits, units))
        if bits != transfer.bits or (0 not in (known, units) and known != units):
            excluded.add(slot)
    slot_bits: dict[StackObject, int] = {}
    events: dict[Block, list[tuple[Operation, int, bool]]] = {}
    stores = False
    for operation, slot, writes in accesses:
        if slot in excluded:
            continue
        bit = slot_bits.setdefault(slot, 1 << len(slot_bits))
        events.setdefault(operation.block, []).append((operation, bit, writes))
        stores |= writes
    if not stores:
        return 0
    order = postorder((function.entry(),), successors=successor_blocks)
    live_in: dict[Block, int] = dict.fromkeys(order, 0)
    changed = True
    while changed:
        changed = False
        for block in order:
            live = _live_out(block, live_in)
            for _, bit, writes in reversed(events.get(block, ())):
                live = live & ~bit if writes else live | bit
            if live != live_in[block]:
                live_in[block] = live
                changed = True
    removed = 0
    for block in order:
        live = _live_out(block, live_in)
        for operation, bit, writes in reversed(events.get(block, ())):
            if writes and not live & bit:
                _remove(function, operation)
                removed += 1
            live = live & ~bit if writes else live | bit
    return removed


def _live_out(block: Block, live_in: dict[Block, int]) -> int:
    live = 0
    for successor in successor_blocks(block):
        live |= live_in.get(successor, 0)
    return live


def _remove(function: MIFunction, operation: Operation) -> None:
    """Remove a store, its state result replaced by its state operand."""
    state = next(
        operand.value
        for operand in operation.operands
        if isinstance(operand.value.type, StateType)
    )
    for result in operation.results:
        assert isinstance(result.type, StateType)
        replace_uses_with(result, state)
        function.value_names.pop(result, None)
    invalidate_operation(operation)
