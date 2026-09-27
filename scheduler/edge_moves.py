"""Hoist the moves out of split edge blocks, after register allocation.

Critical edge splitting gives an edge from a conditional branch a block of its
own, and register allocation puts the edge's moves there: copies into block
arguments, constants rematerialized into their registers. Such a block has to
jump to its successor, since only one predecessor of a join can fall through
into it. `hoist_edge_moves()` moves those instructions in front of the
branch instead, which leaves the block empty for block layout to forward:
the branch goes straight to the join. The other successor then executes them
too, for nothing, which is why only cheap edges' blocks qualify.

A block B qualifies when

- its only predecessor P ends in a conditional branch, and B in a jump;
- every other instruction of B reads and writes registers only: no state,
  which memory accesses and side effects have, and no clobbers;
- nothing they write is live at the end of P towards another successor, is
  read by P's branch (its flags), or is fed on another of P's edges;
- B runs at least a third as often as P's other successors together, going
  by static block frequencies: the moves cost those paths less than the
  jump costs B's.

Operands naming B's block arguments are rewritten to the values P passes on
the edge, which have the same registers; an argument nothing reads any more
goes, with what the edge passes it. The registers of what the edge still
passes count among those the moves must not write. Reloads would need their state
rethreaded and are left in place, and so are instructions writing flags: a
zeroing `xor` has to be a `mov` for that, so the pass runs before late
combining turns one into the other.

Requires SCHEDULED and REGISTERS_ASSIGNED, before block layout.
"""

from __future__ import annotations

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockArgument,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import remove_block_argument
from mir.arbitrary import is_arbitrary
from mir.mifunction import (
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    edge_target_weight,
)
from mir.mioperation import MI_CLOBBERS, ControlFlowShape, MIOperationName
from mir.mistate import StateType
from mir.registers import assigned_register, step_backward
from mir.traits import UNSCHEDULED
from target.registers import RegisterUnits

DEBUG = False

# B has to run at least this share of what P's other successors run together.
_MIN_SHARE = 1 / 3


def _units(value: Value) -> RegisterUnits:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


def _live_in_units(function: MIFunction) -> dict[Block, RegisterUnits]:
    """Register units live at the top of each block, below its arguments."""
    live_in: dict[Block, RegisterUnits] = dict.fromkeys(function.blocks, 0)
    changed = True
    while changed:
        changed = False
        for block in reversed(function.blocks):
            live = 0
            for edge in block.outs:
                live |= live_in[edge.dest]
                for operand in edge.operands:
                    if not is_arbitrary(operand.value):
                        live |= _units(operand.value)
            for operation in reversed(block.operations):
                live = step_backward(operation, live)
            for argument in block.arguments:
                live &= ~_units(argument)
            if live != live_in[block]:
                live_in[block] = live
                changed = True
    return live_in


def _movable(block: Block) -> bool:
    """Whether everything in `block` but its jump reads and writes registers
    only, and none of it writes flags a branch in front of it could read."""
    if not block.operations:
        return False
    name = block.terminator().name
    if not isinstance(name, MIOperationName):
        return False
    if name.control_flow is not ControlFlowShape.JUMP:
        return False
    operations = block.operations[:-1]
    if not operations:
        return False
    for operation in operations:
        if operation.has_trait(UNSCHEDULED) or operation.has_trait(MI_CLOBBERS):
            return False
        for operand in operation.operands:
            if isinstance(operand.value.type, StateType):
                return False
        for result in operation.results:
            if isinstance(result.type, StateType) or assigned_register(result) is None:
                return False
    return True


def _hoist(function: MIFunction, frequencies: BlockFrequencyInfo[Block]) -> bool:
    """Hoist the moves of one block, if any qualifies; whether one did."""
    live_in = _live_in_units(function)
    for block in function.blocks:
        if len(block.ins) != 1 or not _movable(block):
            continue
        edge = block.ins[0]
        predecessor = edge.source
        branch = predecessor.terminator()
        name = branch.name
        if (
            not isinstance(name, MIOperationName)
            or name.control_flow is not ControlFlowShape.CONDITIONAL
        ):
            continue
        others = [other for other in predecessor.outs if other is not edge]
        if not others or any(other.dest is block for other in others):
            continue
        other_weight = sum(frequencies.bounded_weight(other.dest) for other in others)
        if frequencies.bounded_weight(block) < _MIN_SHARE * other_weight:
            continue

        # What the other paths still need at the end of the predecessor.
        blocked = 0
        for operand in branch.operands:
            blocked |= _units(operand.value)
        for other in others:
            blocked |= live_in[other.dest]
            for operand in other.operands:
                if not is_arbitrary(operand.value):
                    blocked |= _units(operand.value)
        operations = block.operations[:-1]
        written = 0
        for operation in operations:
            for result in operation.results:
                written |= _units(result)
        # The edge still passes what the block's arguments need after the
        # moves are gone, the jump's own edge operands, so those registers
        # have to survive the moves too.
        moved = set(operations)
        for argument, operand in zip(block.arguments, edge.operands, strict=True):
            if any(
                not isinstance(use, OpOperand) or use.owner not in moved
                for use in argument.uses
            ):
                blocked |= _units(operand.value)
        if written & blocked:
            continue

        # Operands naming the block's arguments take what the edge passes.
        passed = {
            argument: operand.value
            for argument, operand in zip(block.arguments, edge.operands, strict=True)
        }
        read: list[Value] = []
        for operation in operations:
            for operand in operation.operands:
                value = operand.value
                if isinstance(value, BlockArgument) and value.owner is block:
                    operand.set(passed[value])
                read.append(operand.value)
        before = _insertion_point(predecessor, branch, read, written)
        for operation in operations:
            block.operations.remove(operation)
            index = predecessor.operations.index(before)
            predecessor.operations.insert(index, operation)
            operation.block = predecessor
        # Arguments only the moves read are dead now, and so is what the edge
        # passes them, which would otherwise stay live across the moves.
        for argument in reversed(list(block.arguments)):
            if not argument.uses:
                remove_block_argument(argument)
        if DEBUG:
            print(f"Hoisted {block.name} into {predecessor.name}")
        return True
    return False


def _insertion_point(
    block: Block, branch: Operation, read: list[Value], written: RegisterUnits
) -> Operation:
    """In front of what sets the branch's flags, so that the two stay
    adjacent for macro-fusion, where the moves neither read its other
    results nor write what it reads; in front of the branch otherwise."""
    flags = next(
        (
            operand.value
            for operand in branch.operands
            if isinstance(operand, OpOperand)
        ),
        None,
    )
    if not isinstance(flags, OpResult) or flags.owner.block is not block:
        return branch
    producer = flags.owner
    operations = block.operations
    if operations.index(producer) != operations.index(branch) - 1:
        return branch
    if any(value in producer.results for value in read):
        return branch
    for operand in producer.operands:
        if _units(operand.value) & written:
            return branch
    return producer


def hoist_edge_moves(function: MIFunction) -> None:
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    entry = function.entry()
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(
        loops,
        compute_branch_probabilities(
            loops, successor_blocks, target_weight=edge_target_weight
        ),
    )
    # One block at a time, with liveness afresh: a hoist changes what is live
    # at the end of its predecessor.
    while _hoist(function, frequencies):
        pass
