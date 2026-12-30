"""Plan language-specific exception tables and collect call-site ranges.

Use lsda_plan() on the final block order. During emission, add_call_site()
joins neighbouring ranges with the same pad and action. A gap containing
a call that may unwind needs an entry even when it has no landing pad.
Otherwise the personality can terminate on an exception from that call.

The target writes the resulting table and any references collected in
ModuleExceptions, using the encodings of its object format.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block
from mir.exceptions import ActionTable, FunctionExceptions, action_table
from mir.mifunction import MIFunction, get_value_name, landing_pad_actions
from mir.mioperation import ControlFlowShape, MIOperationName
from mir.notes import Notes


@dataclass(slots=True)
class LSDAPlan:
    """The parts of a function's LSDA that do not depend on addresses."""

    exceptions: FunctionExceptions
    # The landing pad blocks, in the function's block order.
    pads: list[Block]
    table: ActionTable
    # The action field of each landing pad's call sites.
    action: dict[Block, int]


@dataclass(slots=True)
class CallSite:
    """An entry of the call-site table: the range between two labels, the
    landing pad's label or None, and the action."""

    begin: str
    end: str
    pad: str | None
    action: int


@dataclass(slots=True)
class ModuleExceptions:
    """What the functions of a module refer to through indirections."""

    personalities: set[str] = field(default_factory=set)
    type_infos: set[str] = field(default_factory=set)


def lsda_plan(function: MIFunction) -> LSDAPlan | None:
    """The plan of a function with landing pads that say what they catch;
    None for one without."""
    exceptions = function.exceptions
    pads = [
        block for block in function.blocks if landing_pad_actions(block) is not None
    ]
    if exceptions is None or not pads:
        return None
    actions = [landing_pad_actions(block) for block in pads]
    table = action_table(exceptions, [a for a in actions if a is not None])
    return LSDAPlan(
        exceptions, pads, table, dict(zip(pads, table.first_actions, strict=True))
    )


def is_invoke(operation: object) -> bool:
    name = getattr(operation, "name", None)
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.INVOKE
    )


def add_call_site(call_sites: list[CallSite], site: CallSite) -> None:
    """Append `site`, or extend the entry before it where both lead to the
    same landing pad with the same action, or both to none. Between two
    entries stands only code that cannot unwind, as a call that may gets an
    entry of its own, so the code in the middle may have any entry. For
    example `invoke a() unwind %pad`, a call of a `nounwind` function and
    `invoke b() unwind %pad` take one entry."""
    if call_sites:
        last = call_sites[-1]
        if last.pad == site.pad and last.action == site.action:
            last.end = site.end
            return
    call_sites.append(site)


def exception_table_notes(function: MIFunction) -> Notes:
    """What the LSDA says, as notes (`--print-analysis`): the type table on
    the entry block, each landing pad's action on it and the landing pad of
    each invoke on the invoke. Call-site ranges are addresses; the emitted
    assembly has them."""
    notes = Notes()
    plan = lsda_plan(function)
    if plan is None:
        return notes
    infos = ", ".join(
        "null" if i is None else f"@{i}" for i in plan.exceptions.type_infos
    )
    notes.add(
        function.entry(),
        f"personality @{plan.exceptions.personality}, types [{infos}]",
    )
    if plan.table.filters:
        notes.add(function.entry(), f"filters {plan.table.filters}")
    if plan.table.records:
        records = ", ".join(f"({r.filter}, {r.next})" for r in plan.table.records)
        notes.add(function.entry(), f"actions {records}")
    for pad in plan.pads:
        notes.add(pad, f"action {plan.action[pad]}")
    for block in function.blocks:
        for operation in block.operations:
            if is_invoke(operation) and block.outs[1].dest in plan.action:
                pad = block.outs[1].dest
                notes.add(operation, f"lands at ^{get_value_name(pad)}")
    return notes
