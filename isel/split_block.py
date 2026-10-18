"""Split a block of unscheduled generic MIR behind an operation that is to
become control flow.

`split_after()` makes the join a branch around an operation leads to: what
depends on the operation moves there, with the block's terminator and
edges, and the join takes the state as its first argument. The caller puts
its branches into the original block, which ends without a terminator, and
from the blocks between into the join. Effects the moved operations order
independently of the operation are joined into the state before it, so
they stay in front of the branch.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Block, Operation, OpOperand, Value
from ir.mutate import set_edge_source
from mir.arbitrary import is_arbitrary
from mir.jump_table import block_jump_table, set_block_jump_table
from mir.mifunction import MIFunction, set_value_name
from mir.mistate import StateType, type_state
from mir.state_join import join_states


class BlockNames:
    """Makes new blocks of `function`, each with a state argument and a name
    of its own."""

    def __init__(self, function: MIFunction) -> None:
        self.function = function
        self.names = set(function.value_names.values())

    def new(self, stem: str) -> Block:
        name = stem
        index = 0
        while name in self.names:
            index += 1
            name = f"{stem}.{index}"
        self.names.add(name)
        block = Block(parent=self.function)
        set_value_name(block, name)
        block.add_argument(type_state)
        return block


def _state_operand(operation: Operation) -> OpOperand:
    (operand,) = (o for o in operation.operands if isinstance(o.value.type, StateType))
    return operand


def _state_result(operation: Operation) -> Value:
    (result,) = (r for r in operation.results if isinstance(r.type, StateType))
    return result


def _dependents(operation: Operation) -> set[Operation]:
    """The operations of the block that read the results of `operation`,
    transitively, and the terminator: they move behind it."""
    block = operation.block
    assert block is not INVALID_BLOCK
    selected = {block.terminator()}
    pending = [operation]
    while pending:
        current = pending.pop()
        for result in current.results:
            for use in result.uses:
                if (
                    isinstance(use, OpOperand)
                    and use.owner.block is block
                    and use.owner not in selected
                ):
                    selected.add(use.owner)
                    pending.append(use.owner)
    return selected


def split_after(
    operation: Operation, names: BlockNames, stem: str
) -> tuple[Block, Value]:
    """Move the dependents of `operation`, which takes and makes a state,
    into a new block named after `stem`, placed after the old one.

    Return the new block and the state the code replacing `operation` starts
    from in the old one. The moved operations and edges read the new block's
    state argument where they read a state from outside them; the state
    result of `operation` keeps its other uses.
    """
    block = operation.block
    assert block is not INVALID_BLOCK
    moved = _dependents(operation)
    final = names.new(stem)
    for current in tuple(block.operations):
        if current in moved:
            block.operations.remove(current)
            current.block = final
            final.operations.append(current)
    for edge in tuple(block.outs):
        set_edge_source(edge, final)
    if (table := block_jump_table(block)) is not None:
        set_block_jump_table(block, None)
        set_block_jump_table(final, table)
    # States the moved operations read that `operation` does not produce come
    # from effects the block orders independently of it: they go first. What
    # is ordered after nothing stays so.
    own_state = _state_result(operation)
    boundary = [
        operand
        for operand in [
            *(operand for current in final for operand in current.operands),
            *(operand for edge in final.outs for operand in edge.operands),
        ]
        if isinstance(operand.value.type, StateType)
        and not is_arbitrary(operand.value)
        and not (
            isinstance(operand.value.owner, Operation) and operand.value.owner in moved
        )
    ]
    others = [o.value for o in boundary if o.value is not own_state]
    state = join_states(
        block,
        [_state_operand(operation).value, *others],
        fallback=_state_operand(operation).value,
    )
    for operand in boundary:
        operand.set(final.arguments[0])
    position = names.function.blocks.index(block) + 1
    names.function.blocks.insert(position, final)
    return final, state
