"""What the register allocator's analyses say about the printed MIR, for
`cg_test.py --print-analysis=regalloc.NAME` (mir/notes.py, doc/mir_tests.md).

They exist so that a second implementation of the allocator can be compared
with this one analysis by analysis: each is a function of the MIR alone, and
the notes are about the blocks and operations they describe. Value names are
the printed ones; sets are listed in the order the analysis keeps them.
"""

from __future__ import annotations

from analysis.register_pressure import instruction_pressure
from ir.ir import Value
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
