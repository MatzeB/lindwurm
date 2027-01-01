from __future__ import annotations

from collections.abc import Hashable

from ir.ir import INVALID_BLOCK, TERMINATOR, Block, Operation, OperationName, Value
from ir_transform.cse import (
    CSEPolicy,
    StructuralCSE,
    cse_function,
    replace_operation_with,
)
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import ControlFlowShape, MIOperationProperties, mioperation_name
from mir.mistate import type_state

PURE = OperationName("pure")
OTHER = OperationName("other")
USE = OperationName("use")
JUMP = mioperation_name(
    "JUMP", "", MIOperationProperties, (TERMINATOR,), control_flow=ControlFlowShape.JUMP
)
BRANCH = mioperation_name(
    "BRANCH",
    "",
    MIOperationProperties,
    (TERMINATOR,),
    control_flow=ControlFlowShape.CONDITIONAL,
)


def _operation(block: Block, name: OperationName, *operands: Value) -> Operation:
    operation = Operation(name, block)
    for value in operands:
        operation.add_operand(value)
    operation.add_result(type_state)
    block.operations.append(operation)
    return operation


def _diamond() -> tuple[MIFunction, dict[str, Block], Value]:
    """entry -> ^left, right -> join; `x` is an argument of the entry."""
    function = MIFunction(container=None)
    blocks: dict[str, Block] = {}
    for name in ("entry", "left", "right", "join"):
        block = Block(parent=function)
        set_value_name(block, name)
        blocks[name] = block
        function.blocks.append(block)
    x = blocks["entry"].add_argument(type_state)
    for name, successors in (
        ("entry", ("left", "right")),
        ("left", ("join",)),
        ("right", ("join",)),
    ):
        block = blocks[name]
        block.operations.append(
            Operation(BRANCH if len(successors) == 2 else JUMP, block)
        )
        for successor in successors:
            block.add_successor(blocks[successor])
    return function, blocks, x


def _add_before_terminator(
    block: Block, name: OperationName, *operands: Value
) -> Operation:
    operation = _operation(block, name, *operands)
    block.operations.remove(operation)
    block.operations.insert(len(block.operations) - 1, operation)
    return operation


def test_dominating_operation_absorbs_a_later_one() -> None:
    function, blocks, x = _diamond()
    first = _add_before_terminator(blocks["entry"], PURE, x)
    second = _add_before_terminator(blocks["left"], PURE, x)
    use = _add_before_terminator(blocks["left"], USE, second.results[0])
    cse_function(function)
    assert second.block is INVALID_BLOCK
    assert use.operands[0].value is first.results[0]


def test_siblings_do_not_merge() -> None:
    function, blocks, x = _diamond()
    left = _add_before_terminator(blocks["left"], PURE, x)
    right = _add_before_terminator(blocks["right"], PURE, x)
    cse_function(function)
    assert left.block is blocks["left"]
    assert right.block is blocks["right"]


def test_merged_operands_make_their_users_equal() -> None:
    function, blocks, x = _diamond()
    a = _add_before_terminator(blocks["entry"], PURE, x)
    b = _add_before_terminator(blocks["entry"], PURE, x)
    use_a = _add_before_terminator(blocks["entry"], OTHER, a.results[0])
    use_b = _add_before_terminator(blocks["entry"], OTHER, b.results[0])
    cse_function(function)
    # Within a block either may be seen first; one of each pair stays.
    assert (a.block is INVALID_BLOCK) != (b.block is INVALID_BLOCK)
    assert (use_a.block is INVALID_BLOCK) != (use_b.block is INVALID_BLOCK)


class _Picky(CSEPolicy):
    """PURE and OTHER share a key; OTHER absorbs PURE, but only in the same
    block, and two OTHERs are never merged."""

    def key(self, operation: Operation) -> Hashable | None:
        if operation.name not in (PURE, OTHER):
            return None
        return ("kind", tuple(operand.value for operand in operation.operands))

    def merge(self, existing: Operation, new: Operation) -> Operation | None:
        if existing.name is OTHER and new.name is OTHER:
            return None
        if new.name is OTHER:
            if existing.block is not new.block:
                return None
            replace_operation_with(existing, new)
            return new
        replace_operation_with(new, existing)
        return existing


def test_policy_can_let_the_new_operation_survive() -> None:
    function, blocks, x = _diamond()
    pure = _add_before_terminator(blocks["entry"], PURE, x)
    other = _add_before_terminator(blocks["entry"], OTHER, x)
    use = _add_before_terminator(blocks["entry"], USE, pure.results[0])
    cse_function(function, _Picky())
    assert pure.block is INVALID_BLOCK
    assert use.operands[0].value is other.results[0]


def test_declined_merge_keeps_both() -> None:
    function, blocks, x = _diamond()
    first = _add_before_terminator(blocks["entry"], OTHER, x)
    second = _add_before_terminator(blocks["entry"], OTHER, x)
    cse_function(function, _Picky())
    assert first.block is blocks["entry"]
    assert second.block is blocks["entry"]


def test_terminators_are_not_merged() -> None:
    function, blocks, _x = _diamond()
    cse_function(function, StructuralCSE())
    assert blocks["left"].operations[-1].name is JUMP
    assert blocks["right"].operations[-1].name is JUMP
