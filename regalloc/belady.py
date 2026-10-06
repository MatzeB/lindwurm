"""Finite pressure reduction for the experimental two-phase allocator.

Choose a spillable value with distant next use from the failed matching, then
split its entire SSA lifetime into a store and short reloads. This first
version uses whole-value splitting rather than libfirm's CFG working sets.
Generated reloads are not spill candidates, so each retry consumes one of a
finite set of original values. See doc/regalloc_two_phase.md.
"""

from __future__ import annotations

from collections import deque
from collections.abc import Callable
from dataclasses import dataclass

from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, remove_block_argument
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.traits import UNSCHEDULED

from .preference import (
    Choices,
    Key,
    instruction_assignment,
    live_points,
    locations,
    match,
    tracked,
)
from .regalloc import RegAllocContext


@dataclass(slots=True)
class SpillStatistics:
    rounds: int = 0
    spilled_values: int = 0
    rematerialized_values: int = 0
    demoted_arguments: int = 0


def _remove_unused_arguments(function: MIFunction) -> None:
    """Drop dead phi transfers before their edge operands create pressure."""
    entry = function.entry()
    pending = deque(
        argument
        for block in function.blocks
        if block is not entry
        for argument in block.arguments
        if isinstance(argument.type, RegisterClassResult) and not argument.uses
    )
    queued = set(pending)
    while pending:
        argument = pending.popleft()
        assert isinstance(argument.owner, Block)
        queued.remove(argument)
        incoming = dict.fromkeys(
            edge.operands[argument.number].value for edge in argument.owner.ins
        )
        remove_block_argument(argument)
        for value in incoming:
            if (
                isinstance(value.owner, Block)
                and value.owner is not entry
                and isinstance(value.type, RegisterClassResult)
                and not value.uses
                and value not in queued
            ):
                pending.append(value)
                queued.add(value)


def top(block: Block) -> Operation:
    return next(op for op in block.operations if not op.has_trait(UNSCHEDULED))


def rematerializable(value: Value) -> bool:
    return (
        isinstance(value.owner, Operation)
        and isinstance(value.type, RegisterClassResult)
        and len(value.owner.results) == 1
        and not value.owner.operands
        and not value.owner.has_trait(UNSCHEDULED)
        and not getattr(value.owner.properties, "clobbers", 0)
    )


def _after_definition(value: Value, at: Operation) -> Operation:
    """Move a store at `at` up behind `value`'s definition in the same block.

    A demoted argument's incoming operand is often a reload that an earlier
    round placed in front of the edge's terminator. Storing it there instead
    would keep every such reload live across the reloads and stores of the
    rounds in between.
    """
    if (
        isinstance(value.owner, Operation)
        and value.owner.block is at.block
        and value.owner is not at
    ):
        operations = at.block.operations
        return operations[operations.index(value.owner) + 1]
    return at


def split_value(
    ctx: RegAllocContext,
    value: Value,
    edge_insertion_point: Callable[[BlockEdgeOperand], Operation],
    statistics: SpillStatistics,
) -> None:
    """Replace uses with short reloads; keep phi writes away from phi reads.

    A demoted argument receives edge stores into an incoming slot. Its block
    copies that slot to a distinct local slot before normal instructions.
    Backedges therefore cannot overwrite another argument's old local value.
    This intentionally pays an extra load/store pair per demoted argument.
    """
    home = None
    old_uses = list(value.uses)
    remove_argument = False
    if rematerializable(value):
        statistics.rematerialized_values += 1
    else:
        home = ctx.make_spill_slot(value)
        statistics.spilled_values += 1
        if isinstance(value.owner, Block):
            block = value.owner
            if block.ins:
                assert isinstance(value.type, RegisterClassResult)
                incoming = ctx.make_spill_slot(value)
                edges = list(block.ins)
                for edge in edges:
                    operand = edge.operands[value.number]
                    if not is_arbitrary(operand.value):
                        at = _after_definition(
                            operand.value, edge_insertion_point(operand)
                        )
                        ctx.spill(at, operand.value, incoming)
                # Include self/backedge stores that read this argument, and
                # omit incoming operands: removing the argument removes those.
                old_uses = [
                    use
                    for use in value.uses
                    if not (
                        isinstance(use, BlockEdgeOperand)
                        and use.owner.dest is block
                        and use.number == value.number
                    )
                ]
                at = top(block)
                restored = ctx.reload(at, incoming)
                ctx.spill(at, restored, home)
                remove_argument = True
                statistics.demoted_arguments += 1
            else:
                ctx.spill(top(block), value, home)
        else:
            assert isinstance(value.owner, Operation)
            operation = value.owner
            block = operation.block
            at = block.operations[block.operations.index(operation) + 1]
            ctx.spill(at, value, home)
    restored_at: dict[Operation, Value] = {}
    for use in old_uses:
        if isinstance(use, BlockEdgeOperand):
            at = edge_insertion_point(use)
        else:
            assert isinstance(use, OpOperand)
            at = use.owner
        restored = restored_at.get(at)
        if restored is None:
            restored = (
                ctx.rematerialize(at, value) if home is None else ctx.reload(at, home)
            )
            restored_at[at] = restored
        use.set(restored)
    if remove_argument:
        assert isinstance(value.owner, Block)
        assert not value.uses
        remove_block_argument(value)
    elif home is None:
        assert isinstance(value.owner, Operation)
        invalidate_operation(value.owner)


def reduce_pressure(
    ctx: RegAllocContext,
    function: MIFunction,
    edge_insertion_point: Callable[[BlockEdgeOperand], Operation],
) -> SpillStatistics:
    _remove_unused_arguments(function)
    candidates: dict[Value, int] = {}
    for block in function.blocks:
        for value in [
            *block.arguments,
            *(r for op in block.operations for r in op.results),
        ]:
            if not tracked(ctx, value) or ctx.copy_register_class(value) is None:
                continue
            if (
                isinstance(value.owner, Block)
                and block.ins
                and isinstance(value.type, FixedRegisterResult)
            ):
                continue
            if value.uses:
                candidates[value] = len(candidates)
    statistics = SpillStatistics()
    while True:
        statistics.rounds += 1
        entries, after = live_points(ctx, function)
        failing: tuple[Block, Operation | None, dict[Value, None]] | None = None
        for block in function.blocks:
            choices: Choices = {
                value: locations(
                    ctx,
                    value,
                    definition=isinstance(value.owner, Block) and value.owner is block,
                )
                for value in entries[block]
            }
            failed_roles: set[Key] = set()
            if match(choices, failure=failed_roles) is None:
                failing = (
                    block,
                    None,
                    {value: None for value in entries[block] if value in failed_roles},
                )
                break
        if failing is None:
            for block in function.blocks:
                for operation in block.operations:
                    failed_values: set[Value] = set()
                    if (
                        instruction_assignment(
                            ctx, operation, after[operation], failure=failed_values
                        )
                        is None
                    ):
                        live = dict.fromkeys(failed_values)
                        failing = (block, operation, live)
                        break
                if failing is not None:
                    break
        if failing is None:
            return statistics
        block, operation, live = failing
        available = [value for value in live if value in candidates]
        if not available:
            where = operation.name.name if operation is not None else "entry"
            raise NotImplementedError(
                "two-phase allocation: unsatisfiable pressure/constraints at "
                f"{get_value_name(block)}:{where}"
            )
        start = block.operations.index(operation) if operation is not None else -1
        positions = {op: i for i, op in enumerate(block.operations)}

        def priority(
            value: Value,
            positions: dict[Operation, int] = positions,
            start: int = start,
        ) -> tuple[int, bool, int]:
            next_use = min(
                (
                    positions[use.owner]
                    for use in value.uses
                    if isinstance(use, OpOperand)
                    and use.owner in positions
                    and positions[use.owner] > start
                ),
                default=len(positions) + 1,
            )
            return next_use, rematerializable(value), -candidates[value]

        victim = max(available, key=priority)
        del candidates[victim]
        split_value(ctx, victim, edge_insertion_point, statistics)
