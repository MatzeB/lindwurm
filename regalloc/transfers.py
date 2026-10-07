"""Deferred parallel register transfers for two-phase allocation.

Internal multi-result transfers retain simultaneous read/write semantics until
assignment is complete. Retarget eligible producers before serializing copies,
swaps and cycle temporaries. No internal pseudo escapes allocation.
"""

from __future__ import annotations

from collections.abc import Hashable
from dataclasses import dataclass, field

from ir.ir import INVALID_BLOCK, TERMINATOR, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    clobbered_register_units,
    mioperation_name,
)
from mir.registers import assigned_register
from target.registers import Register

from .constraints import assign, locations
from .regalloc import RegAllocContext, duplicate_value

type Key = Hashable


@dataclass(slots=True)
class Move:
    key: Key
    source: Value = field(repr=False)
    destination: Register


def parallel_moves(
    ctx: RegAllocContext,
    before: Operation,
    moves: list[Move],
    reserved: int = 0,
) -> dict[Key, Value]:
    """Serialize a parallel copy, preserving fan-out and cyclic sources."""
    result: dict[Key, Value] = {}
    pending: list[Move] = []
    destination_units = reserved
    for move in moves:
        destination_units |= move.destination.register_units
        if (
            is_arbitrary(move.source)
            or assigned_register(move.source) is move.destination
        ):
            result[move.key] = move.source
        else:
            pending.append(move)
    while pending:
        source_units = 0
        for move in pending:
            reg = assigned_register(move.source)
            assert reg is not None
            source_units |= reg.register_units
        ready = next(
            (
                move
                for move in pending
                if not move.destination.register_units & source_units
            ),
            None,
        )
        if ready is not None:
            copied = duplicate_value(ctx, before, ready.source)
            assign(copied, ready.destination)
            result[ready.key] = copied
            pending.remove(ready)
            continue
        first = pending[0]
        if len(pending) == 2:
            second = pending[1]
            if (
                assigned_register(first.source) is second.destination
                and assigned_register(second.source) is first.destination
            ):
                swapped = ctx.swap(before, first.source, second.source)
                if swapped is not None:
                    for move, value in zip(pending, swapped, strict=True):
                        assign(value, move.destination)
                        result[move.key] = value
                    break
        scratch = next(
            (
                reg
                for reg in locations(ctx, first.source)
                if not reg.register_units & (source_units | destination_units)
            ),
            None,
        )
        if scratch is not None:
            saved = duplicate_value(ctx, before, first.source)
            assign(saved, scratch)
            old = first.source
            for move in pending:
                if move.source is old:
                    move.source = saved
            continue
        # A longer cycle can also be rotated by target swaps. Each successful
        # swap settles at least the first destination, including fan-out uses
        # of either source. Targets without swaps retain the memory fallback.
        partner = next(
            (
                move.source
                for move in pending
                if assigned_register(move.source) is first.destination
            ),
            None,
        )
        if partner is not None:
            old = first.source
            old_register = assigned_register(old)
            assert old_register is not None
            swapped = ctx.swap(before, old, partner)
            if swapped is not None:
                assign(swapped[0], first.destination)
                assign(swapped[1], old_register)
                for move in pending:
                    if move.source is old:
                        move.source = swapped[0]
                    elif move.source is partner:
                        move.source = swapped[1]
                remaining = []
                for move in pending:
                    if assigned_register(move.source) is move.destination:
                        result[move.key] = move.source
                    else:
                        remaining.append(move)
                pending = remaining
                continue
        # This is a permutation temporary, not a pressure-spill decision.
        old = first.source
        slot = ctx.make_spill_slot(old)
        ctx.spill(before, old, slot)
        deferred = [move for move in pending if move.source is old]
        remaining = [move for move in pending if move.source is not old]
        result.update(parallel_moves(ctx, before, remaining, destination_units))
        for move in deferred:
            restored = ctx.reload(before, slot)
            assign(restored, move.destination)
            result[move.key] = restored
        break
    return result


_TRANSFER = mioperation_name("TwoPhaseTransfer", "", MIOperationProperties, ())


@dataclass(slots=True)
class TransferQueue:
    reserved: dict[Operation, int] = field(default_factory=dict, repr=False)

    def add(
        self,
        ctx: RegAllocContext,
        before: Operation,
        moves: list[Move],
        reserved: int = 0,
    ) -> dict[Key, Value]:
        if all(
            is_arbitrary(move.source)
            or assigned_register(move.source) is move.destination
            for move in moves
        ):
            return {move.key: move.source for move in moves}
        operation = Operation(_TRANSFER, INVALID_BLOCK, MIOperationProperties())
        result: dict[Key, Value] = {}
        for move in moves:
            source = move.source
            if is_arbitrary(source):
                result[move.key] = source
                continue
            cls = ctx.copy_register_class(source)
            if cls is None:
                add_mi_operand(
                    operation, FixedRegisterOperand(move.destination), source
                )
                value = operation.add_result(FixedRegisterResult(move.destination))
            else:
                add_mi_operand(operation, RegisterClassOperand(cls), source)
                value = operation.add_result(RegisterClassResult(cls))
                assign(value, move.destination)
            result[move.key] = value
        block = before.block
        operation.block = block
        block.operations.insert(block.operations.index(before), operation)
        self.reserved[operation] = reserved
        return result

    def lower(
        self,
        ctx: RegAllocContext,
        function: MIFunction,
        live_after: dict[Operation, dict[Value, None]],
    ) -> None:
        # Reverse order lets a retargeted transfer result feed the desired
        # location back into an earlier transfer in the same block.
        for block in function.blocks:
            positions = {op: i for i, op in enumerate(block.operations)}
            for transfer in reversed(block.operations):
                if transfer.name is not _TRANSFER:
                    continue
                for operand, result in zip(
                    transfer.operands, transfer.results, strict=True
                ):
                    source = operand.value
                    dest = assigned_register(result)
                    if not isinstance(source.owner, Operation) or dest is None:
                        continue
                    ty = source.type
                    producer = source.owner
                    if (
                        producer.block is not block
                        or producer.has_trait(TERMINATOR)
                        or not isinstance(ty, RegisterClassResult)
                        or ty.tied_to is not None
                        or ty.subregister_index is not None
                        or dest not in ty.register_class
                        or len(source.uses) != 1
                        or assigned_register(source) is dest
                    ):
                        continue
                    start, stop = positions[producer], positions[transfer]
                    if not 0 < stop - start <= 64:
                        continue
                    units = dest.register_units
                    if self.reserved[transfer] & units:
                        continue
                    # A value already alive at the producer may occupy the
                    # destination even if no intervening instruction reads it.
                    if any(
                        value is not source
                        and (reg := assigned_register(value)) is not None
                        and reg.register_units & units
                        for value in live_after[producer]
                    ):
                        continue
                    if clobbered_register_units(producer) & units or any(
                        other is not source
                        and (reg := assigned_register(other)) is not None
                        and reg.register_units & units
                        for other in producer.results
                    ):
                        continue
                    # Check unused writes as well as live values. Instructions
                    # and memory state stay in place; only this result changes.
                    if any(
                        clobbered_register_units(op) & units
                        or any(
                            (reg := assigned_register(value)) is not None
                            and reg.register_units & units
                            for value in (*op.results, *(o.value for o in op.operands))
                        )
                        for op in block.operations[start + 1 : stop]
                    ):
                        continue
                    assign(source, dest)
        for block in function.blocks:
            for transfer in list(block.operations):
                if transfer.name is not _TRANSFER:
                    continue
                moves = []
                for operand, result in zip(
                    transfer.operands, transfer.results, strict=True
                ):
                    register = assigned_register(result)
                    assert register is not None
                    moves.append(Move(result, operand.value, register))
                values = parallel_moves(ctx, transfer, moves, self.reserved[transfer])
                for result in transfer.results:
                    replace_uses_with(result, values[result])
                invalidate_operation(transfer)
