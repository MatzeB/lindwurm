"""Expose hot conditional loop latches after physical register assignment.

A split backedge may contain only a constant right shift and a jump. Moving
that shift before its predecessor's comparison lets ordinary block layout
forward the empty edge and make the comparison the latch. The exit may execute
one additional shift, so require a strongly biased backedge and prove that the
shifted register is dead on the other path. This changes no locations or
preservation decisions; every query uses the existing physical assignments.
"""

from __future__ import annotations

from typing import cast

from graph.dominance import DominatorTree
from ir.ir import Block, Operation
from ir.mutate import remove_block_argument
from mir import analyses
from mir.mifunction import MIFunction, successor_probabilities
from mir.registers import assigned_register, step_backward
from mir.traits import UNSCHEDULED
from passes.analysis import AnalysisManager
from regalloc.post_regalloc_liveness import RegisterLivenessQuery

from .gen import instructions as ins
from .gen.registers import CLS_GR64, R_EFLAGS, R_RSP
from .operands import ImmediateSource2Properties, immediate_number

_COMPARISONS = frozenset(
    (
        ins.I_CMP32rr,
        ins.I_CMP64rr,
        ins.I_CMP32ri,
        ins.I_CMP64ri32,
        ins.I_TEST32rr,
        ins.I_TEST64rr,
    )
)


def _hoist_shift(
    function: MIFunction, block: Block, dominators: DominatorTree[Block]
) -> bool:
    if len(block.ins) != 1 or len(block.outs) != 1:
        return False
    operations = [op for op in block.operations if not op.has_trait(UNSCHEDULED)]
    if (
        len(operations) != 2
        or operations[0].name not in (ins.I_SHR32ri, ins.I_SHR64ri)
        or operations[1].name is not ins.I_JMP_1
    ):
        return False
    shift = operations[0]
    if len(shift.operands) != 1 or len(shift.results) != 2 or shift.results[1].uses:
        return False
    width = 64 if shift.name is ins.I_SHR64ri else 32
    count = immediate_number(cast(ImmediateSource2Properties, shift.properties).src2)
    if count is None or count % width == 0:
        return False
    incoming = block.ins[0]
    source = incoming.source
    header = block.outs[0].dest
    if (
        not dominators.is_reachable(source)
        or not dominators.is_reachable(header)
        or not dominators.dominates(header, source)
        or len(source.outs) != 2
    ):
        return False
    branch = source.terminator()
    if branch.name is not ins.I_JCC_1:
        return False
    probabilities = successor_probabilities(source)
    slot = next(i for i, edge in enumerate(source.outs) if edge is incoming)
    if probabilities is None or probabilities[slot] * 4 <= 3 * (1 << 31):
        return False
    if len(source.operations) < 2:
        return False
    comparison = source.operations[-2]
    if (
        comparison.name not in _COMPARISONS
        or branch.operands[0].value is not comparison.results[0]
    ):
        return False
    register = assigned_register(shift.results[0])
    if register not in CLS_GR64 or register is R_RSP:
        return False
    assert register is not None
    units = register.register_units
    old_input = shift.operands[0].value
    value = (
        incoming.operands[old_input.number].value
        if old_input.owner is block
        else old_input
    )
    if isinstance(value.owner, Operation) and value.owner.block is block:
        return False
    if assigned_register(value) is not register:
        return False
    if any(
        (assigned := assigned_register(operand.value)) is not None
        and assigned.register_units & units
        for operand in comparison.operands
    ):
        return False
    other = source.outs[1 - slot]
    # Retain edge-value reads and argument definitions explicitly, even when
    # an unused argument would not contribute to physical liveness.
    if any(
        (assigned := assigned_register(operand.value)) is not None
        and assigned.register_units & units
        for operand in other.operands
    ) or any(
        (assigned := assigned_register(argument)) is not None
        and assigned.register_units & units
        for argument in other.dest.arguments
    ):
        return False
    query = RegisterLivenessQuery(function, frozenset((register,)))
    live = query.live_out(other.dest)
    for operation in reversed(other.dest.operations):
        live = step_backward(operation, live) & units
    if live & units:
        return False
    # Every comparison here replaces all arithmetic flags and reads none.
    # The shift's flags are unused, so their earlier definition cannot escape.
    assert assigned_register(shift.results[1]) is R_EFLAGS
    shift.operands[0].set(value)
    block.operations.remove(shift)
    shift.block = source
    source.operations.insert(source.operations.index(comparison), shift)
    for argument in reversed(block.arguments.copy()):
        if not argument.uses:
            remove_block_argument(argument)
    return True


def hoist_hot_backedge_shifts(
    function: MIFunction, am: AnalysisManager[MIFunction] | None = None
) -> None:
    """Hoist only guarded edge shifts, before cached liveness is constructed."""
    if not any(
        len(block.ins) == len(block.outs) == 1
        and any(op.name in (ins.I_SHR32ri, ins.I_SHR64ri) for op in block.operations)
        for block in function.blocks
    ):
        return
    dominators = (am or AnalysisManager(function)).get_analysis(analyses.dominators)
    for block in function.blocks:
        _hoist_shift(function, block, dominators)
