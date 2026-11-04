"""What the register allocator's analyses say about the printed MIR, for
`cg_test.py --print-analysis=regalloc.NAME` (mir/notes.py, doc/regalloc.md).

They exist so that a second implementation of the allocator can be compared
with this one analysis by analysis: each is a function of the MIR alone, and
the notes are about the blocks and operations they describe. Value names are
the printed ones; sets are listed in the order the analysis keeps them. The
formats are matched literally by the other implementation, so they change
only together with it.

The analyses see the MIR as printed. The allocator itself computes them
after preparing the function (class narrowing, operand constraints, carried
loop invariants), so a dump of the MIR before `x86_allocate_registers` can
differ from what the allocator saw where that preparation changed something.
The functions here are target-neutral; the target supplies its pressure banks
and copy classes (x86/regalloc_analyses.py).
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Sequence

from analysis.block_frequency import BlockFrequencyInfo, compute_block_frequencies
from analysis.register_pressure import PressureBank, instruction_pressure
from graph.loops import LoopInfo, compute_loopinfo
from ir.ir import Block, Value, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction, get_value_name
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.notes import Notes
from mir.register import RegisterClass
from mir.registers import assigned_register
from mir.traits import UNSCHEDULED
from regalloc.flow import Summary, compute_flow
from regalloc.liveness import compute_liveness, liveness_step_backward


def _names(values: Iterable[Value]) -> str:
    return " ".join(f"%{get_value_name(value)}" for value in values)


def liveness_notes(function: MIFunction) -> Notes:
    """The values live into and out of each block, in the order the sparse
    liveness found them (regalloc/liveness.py)."""
    notes = Notes()
    liveness = compute_liveness(set(), function)
    for block in function.blocks:
        info = liveness[block]
        notes.add(block, f"in {_names(info.live_in)}".rstrip())
        notes.add(block, f"out {_names(info.live_out)}".rstrip())
    return notes


def pressure_notes(function: MIFunction, banks: Sequence[PressureBank]) -> Notes:
    """The register demand of each bank at each instruction, as
    `instruction_pressure()` counts it with the values live after it
    (analysis/register_pressure.py). Needs scheduled MIR before allocation."""
    if not function.has_property(SCHEDULED) or function.has_property(
        REGISTERS_ASSIGNED
    ):
        raise ValueError("register pressure requires scheduled MIR before allocation")
    notes = Notes()
    liveness = compute_liveness(set(), function)
    for block in function.blocks:
        live = dict(liveness[block].live_out)
        for operation in reversed(block.operations):
            if not operation.has_trait(UNSCHEDULED):
                counts = (
                    f"{bank.name}={instruction_pressure(bank, operation, live)}"
                    for bank in banks
                )
                notes.add(operation, " ".join(counts))
            liveness_step_backward(set(), operation, live)
    return notes


def _summary_text(summary: Summary) -> str:
    hints = ",".join(
        f"{hint.register.name}:{hint.weight:.6f}:{hint.distance}"
        for hint in summary.hints
    )
    return (
        f"distance={summary.distance} weight={summary.use_weight:.6f} "
        f"clobber={hex(summary.may_clobber)} "
        f"affinity={hex(summary.affinity_clobbers)} "
        f"before={hex(summary.local_before_use)} hints=[{hints}]"
    )


def _loops_and_frequencies(
    function: MIFunction,
) -> tuple[LoopInfo[Block], BlockFrequencyInfo[Block]]:
    """As `allocate_registers()` computes them."""
    info = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return info, compute_block_frequencies(info, mir_branch_probabilities(info))


def loops_notes(function: MIFunction) -> Notes:
    """The loop depth of each block, whether it heads its loop, and its
    block frequency (analysis/block_frequency.py), which the allocator
    weighs its choices by. A block no path from the entry reaches has depth
    0 and frequency 0."""
    notes = Notes()
    info, frequencies = _loops_and_frequencies(function)
    for block in function.blocks:
        loop = info.node2loop.get(block)
        depth = 0 if loop is None else loop.depth
        header = loop is not None and loop.depth > 0 and loop.members[0] is block
        notes.add(
            block,
            f"depth {depth}{' header' if header else ''} "
            f"frequency {frequencies.frequency(block):.6f}",
        )
    return notes


def _is_register_value(value: Value) -> bool:
    return isinstance(value.type, (RegisterClassResult, FixedRegisterResult))


def flow_notes(
    function: MIFunction,
    copy_register_class: Callable[[Value], RegisterClass | None],
) -> Notes:
    """What the allocator's lookahead (regalloc/flow.py) says about each
    block argument at the top of its block and each register result where
    it is defined: the distance of its next use, the weight of its uses and
    the registers it may lose, as units, and wants, as hints. Needs
    scheduled MIR."""
    if not function.has_property(SCHEDULED):
        raise ValueError("the allocator's lookahead requires scheduled MIR")
    notes = Notes()
    info, frequencies = _loops_and_frequencies(function)
    liveness = compute_liveness(set(), function)
    flow = compute_flow(function, liveness, info, frequencies, copy_register_class)
    for block in function.blocks:
        cursor = flow.cursor(block)
        for argument in block.arguments:
            if _is_register_value(argument):
                summary = _summary_text(cursor.lookahead(argument))
                notes.add(block, f"%{get_value_name(argument)}: {summary}")
        for operation in block.operations:
            cursor.move(operation)
            for result in operation.results:
                if _is_register_value(result):
                    summary = _summary_text(cursor.lookahead(result))
                    notes.add(operation, f"%{get_value_name(result)}: {summary}")
    return notes


def _registers(values: Iterable[Value]) -> str:
    parts = []
    for value in values:
        register = assigned_register(value)
        name = "-" if register is None else register.name
        parts.append(f"%{get_value_name(value)}:{name}")
    return " ".join(parts)


def state_notes(function: MIFunction) -> Notes:
    """The register of each block argument and of each value live into and
    out of each block, in the order liveness found them, `-` for a value
    without one. Meant for allocated MIR."""
    notes = Notes()
    liveness = compute_liveness(set(), function)
    for block in function.blocks:
        info = liveness[block]
        notes.add(block, f"args {_registers(block.arguments)}".rstrip())
        notes.add(block, f"in {_registers(info.live_in)}".rstrip())
        notes.add(block, f"out {_registers(info.live_out)}".rstrip())
    return notes
