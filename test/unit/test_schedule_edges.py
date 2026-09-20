"""Edge uses belong to the source terminator, wherever isel left it."""

from __future__ import annotations

import pytest

from ir.ir import TERMINATOR, Block, Operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    ControlFlowShape,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
)
from scheduler.schedule import schedule_function
from target.registers import Register, RegisterClass

REGISTER = Register("r", 1, "r", {})
CLS = RegisterClass("general", 1, True, 8, 64, (REGISTER,))


def _op(block: Block, name: str, shape: ControlFlowShape) -> Operation:
    traits = () if shape is ControlFlowShape.NONE else (TERMINATOR,)
    opcode = mioperation_name(
        name, "", MIOperationProperties, traits, control_flow=shape
    )
    operation = Operation(opcode, block, MIOperationProperties())
    block.operations.append(operation)
    return operation


def _function() -> tuple[MIFunction, Block, Block]:
    function = MIFunction(container=None)
    source, exit_block = Block(parent=function), Block(parent=function)
    source.name, exit_block.name = "source", "exit"
    function.blocks.extend((source, exit_block))
    exit_block.add_argument(RegisterClassResult(CLS))
    return function, source, exit_block


def test_edge_use_is_attributed_to_an_unscheduled_terminator() -> None:
    function, source, exit_block = _function()
    # The terminator comes first and the edge value's own input last, so taking
    # the last operation for the terminator would order `user` before `input`.
    terminator = _op(source, "exit", ControlFlowShape.EXIT)
    user = _op(source, "user", ControlFlowShape.NONE)
    input_operation = _op(source, "input", ControlFlowShape.NONE)
    input_value = input_operation.add_result(RegisterClassResult(CLS))
    add_mi_operand(user, RegisterClassOperand(CLS), input_value)
    source.add_successor(exit_block, (user.add_result(RegisterClassResult(CLS)),))

    schedule_function(function)

    assert source.operations == [input_operation, user, terminator]


def test_edge_use_without_a_terminator_is_reported() -> None:
    function, source, exit_block = _function()
    definition = _op(source, "define", ControlFlowShape.NONE)
    source.add_successor(exit_block, (definition.add_result(RegisterClassResult(CLS)),))

    with pytest.raises(Exception, match="source: block with edges has no terminator"):
        schedule_function(function)
