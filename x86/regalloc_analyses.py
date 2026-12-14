"""The x86 bindings of the register allocator's analyses
(regalloc/analyses.py): the pressure banks of `x86_pressure_banks()` and the
copy classes of `copy_register_class()`, which the allocator hands its own
lookahead. The target-neutral analyses go into `cg_test.py`'s `ANALYSES` as
they are.
"""

from __future__ import annotations

from mir.mifunction import MIFunction
from mir.notes import Notes
from regalloc.analyses import flow_notes, pressure_notes

from .mutate import copy_register_class
from .register_pressure import x86_pressure_banks


def x86_pressure_notes(function: MIFunction) -> Notes:
    """`regalloc.pressure`: the demand of each bank at each instruction."""
    return pressure_notes(function, x86_pressure_banks(function))


def x86_flow_notes(function: MIFunction) -> Notes:
    """`regalloc.flow`: the lookahead with the allocator's copy classes."""
    return flow_notes(function, copy_register_class)
