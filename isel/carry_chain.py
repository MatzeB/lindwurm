"""Whether a link of a carry chain can take its carry in the flags.

A link of `g.add_carry` or `g.sub_borrow` takes the carry out of the link
before in the flags where that link is in the same block, nothing else
reads the carry, and nothing that may clobber the flags has to run
between the two: a call, or computing an operand of the second link from
the first (chained_carry()). Otherwise the carry travels as a value.
doc/wide_integers.md, "Carry chains", has the walk and its budget.
"""

from __future__ import annotations

from collections.abc import Mapping

from ir.ir import Block, Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ext_ops import I_AddCarry, I_SubBorrow
from isel.generic_ops import I_Call, I_InlineAsmCall, I_ZExt
from mir.definition_order import definition_order
from mir.mistate import type_state

CARRY_OPERATIONS = frozenset((I_AddCarry, I_SubBorrow))


def _needed_before(producer: Operation, call: Operation) -> bool:
    """Whether the first link needs this call to have returned."""
    pending = [operand.value.owner for operand in producer.operands]
    seen: set[Operation] = set()
    while pending and len(seen) < 64:
        owner = pending.pop()
        if not isinstance(owner, Operation) or owner.block is not call.block:
            continue
        if owner is call:
            return True
        if owner not in seen:
            seen.add(owner)
            pending.extend(operand.value.owner for operand in owner.operands)
    return False


def _record_depths(depths: dict[Operation, int], block: Block) -> None:
    """Longest local dependency path, or -1 if a call may be on it.

    Selection builds a separate function, so the source DAG stays fixed.
    A shallower input cannot depend on the producer. Never skip a path
    to a call this way: it needs the separate _needed_before check.
    """
    for op in definition_order([block])[block]:
        depth = 0
        if op.name in (I_Call, I_InlineAsmCall):
            depth = -1
        else:
            for operand in op.operands:
                owner = operand.value.owner
                if not isinstance(owner, Operation) or owner.block is not block:
                    continue
                parent = depths[owner]
                if parent < 0:
                    depth = -1
                    break
                depth = max(depth, parent + 1)
        depths[op] = depth


def _chain_can_schedule(
    standing: Mapping[Operation, Value | None],
    depths: dict[Operation, int],
    producer: Operation,
    link: Operation,
) -> bool:
    """Check that computing operands or crossing an effect needn't clobber CF."""
    pending = [
        value for value in g.data_inputs(link)[:2] if value.owner is not producer
    ]
    before = standing.get(producer)
    after = standing.get(link)
    if after is not None:
        pending.append(after)
    limit = depths.get(producer, 0)
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value is before or value in seen:
            continue
        owner = value.owner
        if not isinstance(owner, Operation) or owner.block is not link.block:
            continue
        if owner is producer:
            return False
        if limit > 0 and 0 <= depths[owner] < limit:
            continue
        if len(seen) == 64:
            # Pay for the block walk once, only on exhausting the budget.
            if producer not in depths:
                _record_depths(depths, link.block)
                return _chain_can_schedule(standing, depths, producer, link)
            return False
        seen.add(value)
        if owner.name in (I_Call, I_InlineAsmCall):
            if not _needed_before(producer, owner):
                return False
            # A call both links need runs before either of them.
            continue
        pending.extend(
            operand.value
            for operand in owner.operands
            if value.type is not type_state or operand.value.type is type_state
        )
    return True


def chained_carry(
    standing: Mapping[Operation, Value | None],
    depths: dict[Operation, int],
    carry: Value,
    link: Operation,
) -> Operation | None:
    """The link whose carry out `link` takes in the flags, if it can:
    `standing` is standing_states() of the source function, `depths` a
    cache this fills."""
    producer = carry.owner
    if (
        not isinstance(producer, Operation)
        or producer.name not in CARRY_OPERATIONS
        or carry.number != 1
        or producer.block is not link.block
    ):
        return None
    # Aggregate extraction and comparison simplification may leave the
    # now-unused byte extension of an intrinsic's carry in the graph.
    live_uses = 0
    for use in carry.uses:
        if (
            isinstance(use, OpOperand)
            and use.owner.name is I_ZExt
            and not use.owner.results[0].uses
        ):
            continue
        live_uses += 1
        if live_uses > 1:
            return None
    if _chain_can_schedule(standing, depths, producer, link):
        return producer
    return None
