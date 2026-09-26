"""
Code placement: decide which block each operation belongs in.

Instruction selection leaves an operation in the block of the LLVM instruction
it came from, and constants and addresses in the entry block. Where an
operation may go is a matter of the values it reads and of who reads its own,
though: anywhere on the path of the dominator tree from the deepest definition
among its operands down to the nearest common dominator of its uses. This is
the global code motion of Click's "Global Code Motion / Global Value
Numbering": hoist everything as far as it goes, then sink it to the best block
that is still above all uses. Nothing is duplicated.

`schedule_function()` orders the operations within their blocks afterwards.
The reasons, what is pinned and what is left to do are in doc/placement.md.
"""

from __future__ import annotations

from collections.abc import Iterator

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import compute_loopinfo
from ir.ir import (
    TERMINATOR,
    Block,
    BlockArgument,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    OpResult,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation
from ir_opt.cse import CSEPolicy, cse_function
from mir.mifunction import MIFunction, edge_target_weight, get_value_name
from mir.mioperation import FixedRegisterResult, is_mi_operation
from mir.mistate import AntiDependencyType, StateType
from mir.traits import UNSCHEDULED
from target.registers import Register

DEBUG = False


def _is_unspillable(value_type: object, registers: frozenset[Register]) -> bool:
    return isinstance(value_type, FixedRegisterResult) and any(
        register.register_units & value_type.register.register_units
        for register in registers
    )


def _is_pinned(operation: Operation, registers: frozenset[Register]) -> bool:
    """Whether `operation` has to stay in the block it is in.

    Anything that takes part in the state chain does: every block has a state
    argument of its own, which confines the operation to its block as it is,
    and what orders against memory, may trap or has an effect must not run on
    paths it was not on. An operation reading an unspillable register stays
    because that value cannot follow it across a block boundary; its definition
    is brought to it instead, see _sink(). An UNSCHEDULED operation has no
    position to move: IMPLICIT_DEF, which is never live, stays in the start
    block.
    """
    if (
        not is_mi_operation(operation)
        or operation.has_trait(TERMINATOR)
        or operation.has_trait(UNSCHEDULED)
    ):
        return True
    for operand in operation.operands:
        value = operand.value
        if not isinstance(value, Value):
            return True
        if isinstance(value.type, (StateType, AntiDependencyType)):
            return True
        if _is_unspillable(value.type, registers):
            return True
    return any(
        isinstance(result.type, (StateType, AntiDependencyType))
        for result in operation.results
    )


def _definition_block(value: Value) -> Block:
    if isinstance(value, OpResult):
        return value.owner.block
    assert isinstance(value, BlockArgument)
    return value.owner


def _move(operation: Operation, block: Block) -> None:
    """Into `block`, in front of its terminator. The order within a block is
    the scheduler's business."""
    operation.block.operations.remove(operation)
    operations = block.operations
    index = len(operations)
    while index > 0 and operations[index - 1].has_trait(TERMINATOR):
        index -= 1
    operations.insert(index, operation)
    operation.block = block


def _describe(operation: Operation) -> str:
    names = ", ".join(get_value_name(result) for result in operation.results)
    return f"{names} = {operation.name.name}"


def _defining_operations(operation: Operation) -> Iterator[Operation]:
    for operand in operation.operands:
        value = operand.value
        if isinstance(value, OpResult):
            yield value.owner


def _using_operations(operation: Operation) -> Iterator[Operation]:
    # A list, because removing a user that is unused itself changes the uses.
    return iter(
        [
            use.owner
            for result in operation.results
            for use in result.uses
            if isinstance(use, OpOperand)
        ]
    )


def _hoist(
    function: MIFunction,
    tree: DominatorTree[Block],
    registers: frozenset[Register],
) -> None:
    """Move every operation up to the deepest definition among its operands.

    The definitions of the operands all dominate the operation, so they lie on
    one path of the tree and one of them is below the others. An operation
    without operands goes to the entry.
    """
    entry = function.entry()
    visited: set[Operation] = set()
    for start_block in tree.preorder:
        for start in list(start_block.operations):
            if start in visited:
                continue
            visited.add(start)
            # Definitions first, since where they end up is what counts.
            stack = [(start, _defining_operations(start))]
            while stack:
                operation, definitions = stack[-1]
                definition = next(definitions, None)
                if definition is not None:
                    if definition not in visited:
                        visited.add(definition)
                        stack.append((definition, _defining_operations(definition)))
                    continue
                stack.pop()
                if not tree.is_reachable(operation.block):
                    continue
                if _is_pinned(operation, registers):
                    continue
                early = entry
                for operand in operation.operands:
                    value = operand.value
                    assert isinstance(value, Value)  # _is_pinned() checked
                    block = _definition_block(value)
                    if tree.depth(block) > tree.depth(early):
                        early = block
                if early is not operation.block:
                    if DEBUG:
                        print(
                            f"Hoist {_describe(operation)}: "
                            f"{operation.block.name} -> {early.name}"
                        )
                    _move(operation, early)


def _use_blocks(operation: Operation, tree: DominatorTree[Block]) -> list[Block]:
    """The blocks the results of `operation` have to be available in. A value
    passed along an edge has to be there at the end of the edge's source."""
    blocks: list[Block] = []
    for result in operation.results:
        for use in result.uses:
            if isinstance(use, BlockEdgeOperand):
                block = use.owner.source
            else:
                assert isinstance(use, OpOperand)
                block = use.owner.block
            # Code the entry does not reach holds nothing in place.
            if tree.is_reachable(block):
                blocks.append(block)
    return blocks


def _sink(
    tree: DominatorTree[Block],
    frequencies: BlockFrequencyInfo[Block],
    registers: frozenset[Register],
) -> None:
    """Move every operation down towards its uses, and out of loops.

    The lowest block an operation may be in is the nearest common dominator of
    its uses, and every block on the tree path from where it is now down to
    that one will do. It goes to the one that runs least often, and to the
    lowest of several that do. As late as possible would be the wrong aim by
    itself: it takes what a loop leaves unchanged into the loop.

    An operation nothing uses is removed; whatever is not pinned has no effect
    but its results.
    """
    visited: set[Operation] = set()
    for start_block in reversed(tree.preorder):
        for start in reversed(list(start_block.operations)):
            if start in visited:
                continue
            visited.add(start)
            # Users first, since where they end up is what counts.
            stack = [(start, _using_operations(start))]
            while stack:
                operation, users = stack[-1]
                user = next(users, None)
                if user is not None:
                    if user not in visited:
                        visited.add(user)
                        stack.append((user, _using_operations(user)))
                    continue
                stack.pop()
                if not tree.is_reachable(operation.block):
                    continue
                if _is_pinned(operation, registers):
                    continue
                if not any(result.uses for result in operation.results):
                    if DEBUG:
                        print(f"Remove unused {_describe(operation)}")
                    invalidate_operation(operation)
                    continue
                use_blocks = _use_blocks(operation, tree)
                if not use_blocks:
                    continue
                late = use_blocks[0]
                for block in use_blocks[1:]:
                    late = tree.nearest_common_dominator(late, block)
                early = operation.block
                assert tree.dominates(early, late)

                best = late
                # An unspillable register cannot leave its block, so what
                # defines one goes to its users, which are pinned, whatever
                # the block costs. With users in several blocks the scheduler
                # has to clone it.
                if not any(
                    result.uses and _is_unspillable(result.type, registers)
                    for result in operation.results
                ):
                    block = late
                    while block is not early:
                        dominator = tree.immediate_dominator(block)
                        assert dominator is not None
                        block = dominator
                        if frequencies.frequency(block) < frequencies.frequency(best):
                            best = block
                if best is not early:
                    if DEBUG:
                        print(
                            f"Sink {_describe(operation)}: {early.name} -> {best.name}"
                        )
                    _move(operation, best)


def _restore_order(block: Block, original: list[Operation]) -> None:
    """Put what is in `block` as it was before back into the order it had.

    An operation that was hoisted and came back has been appended, and the
    scheduler goes by the order it finds where it has a choice. Placement
    should only show where it changed a block.
    """
    operations = block.operations
    arrived = set(operations).difference(original)
    terminators = [op for op in operations if op.has_trait(TERMINATOR)]
    stayed = [
        op for op in original if op._block is block and not op.has_trait(TERMINATOR)
    ]
    block.operations = stayed + [op for op in operations if op in arrived] + terminators
    assert len(block.operations) == len(operations)


def place_operations(
    function: MIFunction,
    unspillable_registers: frozenset[Register] = frozenset(),
    cse_policy: CSEPolicy | None = None,
) -> None:
    """Put every operation that is free to move into the block that suits it.

    Between the two steps is the moment for common subexpressions: operations
    of the same opcode, properties and operands have been hoisted into the same
    block, wherever they came from, so CSE finds them all. This is the only
    place CSE runs; `cse_policy` decides what is equal, see `ir_opt/cse.py`.
    """
    entry = function.entry()
    original = {block: list(block.operations) for block in function.blocks}
    tree = compute_dominator_tree(entry, predecessor_blocks, successor_blocks)
    _hoist(function, tree, unspillable_registers)
    cse_function(function, cse_policy, tree)

    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    probabilities = compute_branch_probabilities(
        loops, successor_blocks, target_weight=edge_target_weight
    )
    frequencies = compute_block_frequencies(loops, probabilities)
    _sink(tree, frequencies, unspillable_registers)
    for block, operations in original.items():
        _restore_order(block, operations)
