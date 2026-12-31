"""Scheduling preserves dependencies for edge operands and live-through values."""

from __future__ import annotations

import pytest

from ir.ir import TERMINATOR, Block, Operation
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import (
    ControlFlowShape,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
)
from mir.mistate import join_states, type_state
from mir.registers import Register, RegisterClass
from scheduler.schedule import schedule_function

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
    set_value_name(source, "source")
    set_value_name(exit_block, "exit")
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


def test_terminator_placement_preserves_live_through_dependency_order() -> None:
    function, source, exit_block = _function()
    body = Block(parent=function)
    set_value_name(body, "body")
    function.blocks.insert(1, body)
    definition = _op(source, "define", ControlFlowShape.NONE)
    value = definition.add_result(RegisterClassResult(CLS))
    user = _op(source, "user", ControlFlowShape.NONE)
    add_mi_operand(user, RegisterClassOperand(CLS), value)
    result = user.add_result(RegisterClassResult(CLS))
    jump = _op(source, "jump", ControlFlowShape.JUMP)
    source.add_successor(body)

    # A direct use in a successor, rather than an edge operand, leaves the jump
    # independent of both local instructions. RPO can put it before the chain;
    # swapping it with the last instruction would put `user` before `define`.
    consumer = _op(body, "consume", ControlFlowShape.NONE)
    add_mi_operand(consumer, RegisterClassOperand(CLS), result)
    returned = consumer.add_result(RegisterClassResult(CLS))
    terminator = _op(body, "exit", ControlFlowShape.EXIT)
    body.add_successor(exit_block, (returned,))

    schedule_function(function)

    assert source.operations == [definition, user, jump]
    assert body.operations == [consumer, terminator]


def test_unread_state_join_does_not_schedule_its_inputs_first() -> None:
    function, source, exit_block = _function()
    load = _op(source, "load", ControlFlowShape.NONE)
    value = load.add_result(RegisterClassResult(CLS))
    state = load.add_result(type_state)
    join = join_states(source, [state, source.add_argument(type_state)])
    # The returned computation needs more registers than the load. Walking
    # the unused join first would keep the load live throughout it.
    left = _op(source, "left", ControlFlowShape.NONE)
    right = _op(source, "right", ControlFlowShape.NONE)
    combine = _op(source, "combine", ControlFlowShape.NONE)
    for operand in (left, right):
        add_mi_operand(
            combine,
            RegisterClassOperand(CLS),
            operand.add_result(RegisterClassResult(CLS)),
        )
    terminator = _op(source, "exit", ControlFlowShape.EXIT)
    add_mi_operand(terminator, RegisterClassOperand(CLS), value)
    source.add_successor(exit_block, (combine.add_result(RegisterClassResult(CLS)),))

    schedule_function(function)

    assert source.operations.index(combine) < source.operations.index(load)
    assert source.operations[-2:] == [join.owner, terminator]
