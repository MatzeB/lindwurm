"""What the register allocator's analyses say about the printed MIR, for
`cg_test.py --print-analysis=regalloc.NAME` (mir/notes.py, doc/mir_tests.md).

They exist so that a second implementation of the allocator can be compared
with this one analysis by analysis: each is a function of the MIR alone, and
the notes are about the blocks and operations they describe. Value names are
the printed ones; sets are listed in the order the analysis keeps them.
"""

from __future__ import annotations

from analysis.block_frequency import compute_block_frequencies
from analysis.register_pressure import instruction_pressure
from graph.loops import compute_loopinfo
from ir.ir import Value, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.registers import assigned_register
from regalloc.flow import Summary, compute_flow
from x86.mutate import copy_register_class
from mir.mifunction import MIFunction, get_value_name
from mir.notes import Notes
from mir.traits import UNSCHEDULED
from regalloc.liveness import compute_liveness, liveness_step_backward
from x86.register_pressure import x86_pressure_banks


def _names(values: object) -> str:
    return " ".join(f"%{get_value_name(v)}" for v in values)  # type: ignore[attr-defined]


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


def pressure_notes(function: MIFunction) -> Notes:
    """The register demand of the GPR and XMM banks at each instruction, as
    `instruction_pressure()` counts it with the values live after it
    (analysis/register_pressure.py). Needs scheduled MIR before allocation."""
    notes = Notes()
    banks = x86_pressure_banks(function)
    liveness = compute_liveness(set(), function)
    for block in function.blocks:
        live: dict[Value, None] = dict(liveness[block].live_out)
        for operation in reversed(block.operations):
            if not operation.has_trait(UNSCHEDULED):
                counts = (
                    f"{bank.name}={instruction_pressure(bank, operation, live)}"
                    for bank in banks
                )
                notes.add(operation, " ".join(counts))
            liveness_step_backward(set(), operation, live)
    return notes


def _units_text(units: int) -> str:
    return hex(units)


def _summary_text(summary: Summary) -> str:
    hints = ",".join(
        f"{hint.register.name}:{hint.weight:.6f}:{hint.distance}"
        for hint in summary.hints
    )
    return (
        f"distance={summary.distance} weight={summary.use_weight:.6f} "
        f"clobber={_units_text(summary.may_clobber)} "
        f"affinity={_units_text(summary.affinity_clobbers)} "
        f"before={_units_text(summary.local_before_use)} hints=[{hints}]"
    )


def _loops_and_frequencies(function: MIFunction):  # type: ignore[no-untyped-def]
    info = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    return info, compute_block_frequencies(info, mir_branch_probabilities(info))


def loops_notes(function: MIFunction) -> Notes:
    """The loop depth of each block, whether it heads its loop, and its
    block frequency (analysis/block_frequency.py), which the allocator
    weighs its choices by."""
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


def flow_notes(function: MIFunction) -> Notes:
    """What the allocator's lookahead (regalloc/flow.py) says about each
    block argument at the top of its block and each register result where
    it is defined: the distance of its next use, the weight of its uses and
    the registers it may lose, as units, and wants, as hints."""
    notes = Notes()
    info, frequencies = _loops_and_frequencies(function)
    liveness = compute_liveness(set(), function)
    flow = compute_flow(function, liveness, info, frequencies, copy_register_class)
    for block in function.blocks:
        cursor = flow.cursor(block)
        for argument in block.arguments:
            if isinstance(argument.type, (RegisterClassResult, FixedRegisterResult)):
                notes.add(
                    block,
                    f"%{get_value_name(argument)}: "
                    f"{_summary_text(cursor.lookahead(argument))}",
                )
        for operation in block.operations:
            cursor.move(operation)
            for result in operation.results:
                if isinstance(result.type, (RegisterClassResult, FixedRegisterResult)):
                    notes.add(
                        operation,
                        f"%{get_value_name(result)}: "
                        f"{_summary_text(cursor.lookahead(result))}",
                    )
    return notes


def state_notes(function: MIFunction) -> Notes:
    """The register of each block argument and of each value live into and
    out of each block, in the order liveness found them. Needs allocated
    MIR."""
    notes = Notes()
    liveness = compute_liveness(set(), function)

    def registers(values: object) -> str:
        parts = []
        for value in values:  # type: ignore[attr-defined]
            register = assigned_register(value)
            parts.append(
                f"%{get_value_name(value)}:{'-' if register is None else register.name}"
            )
        return " ".join(parts)

    for block in function.blocks:
        info = liveness[block]
        notes.add(block, f"args {registers(block.arguments)}".rstrip())
        notes.add(block, f"in {registers(info.live_in)}".rstrip())
        notes.add(block, f"out {registers(info.live_out)}".rstrip())
    return notes
