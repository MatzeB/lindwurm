from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import TERMINATOR, Block, Operation
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import (
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationProperties,
    mioperation_name,
)
from mir.mistate import type_state
from mir.registers import Register
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment
from x86.dialect import X86_DIALECT


def _operation(block: Block, shape: ControlFlowShape) -> Operation:
    name = mioperation_name(
        shape.name,
        "",
        MIOperationProperties,
        () if shape is ControlFlowShape.NONE else (TERMINATOR,),
        control_flow=shape,
    )
    operation = Operation(name, block, MIOperationProperties())
    block.operations.append(operation)
    return operation


def _function(shape: ControlFlowShape, edge_count: int) -> MIFunction:
    function = MIFunction(container=None)
    source, dest, exit_block = (Block(parent=function) for _ in range(3))
    set_value_name(source, "source")
    set_value_name(dest, "dest")
    set_value_name(exit_block, "exit")
    function.blocks.extend((source, dest, exit_block))
    _operation(source, ControlFlowShape.NONE)
    _operation(source, shape)
    _operation(dest, ControlFlowShape.EXIT)
    dest.add_successor(exit_block)
    for _ in range(edge_count):
        source.add_successor(exit_block if shape is ControlFlowShape.EXIT else dest)
    return function


def _errors(function: MIFunction) -> list[str]:
    """The verifier's messages, but for blocks the entry does not reach: the
    shapes without edges leave `dest` so."""
    ctx = MIVerifyContext(dialect=X86_DIALECT)
    check_function(ctx, function)
    return [
        error for error in ctx.errors if "Not reachable from the entry" not in error
    ]


@pytest.mark.parametrize(
    "shape, expected",
    [
        (ControlFlowShape.JUMP, 1),
        (ControlFlowShape.CONDITIONAL, 2),
        (ControlFlowShape.CONDITIONAL_FIXED, 2),
        (ControlFlowShape.EXIT, 1),
        (ControlFlowShape.NORETURN, 0),
    ],
)
@pytest.mark.parametrize("edge_count", [0, 1, 2, 3])
def test_control_flow_edge_count(
    shape: ControlFlowShape, expected: int, edge_count: int
) -> None:
    errors = _errors(_function(shape, edge_count))
    if edge_count == expected:
        assert not errors, "\n".join(errors)
    else:
        assert errors == [
            f"Block ^source: Operation {shape.name}: {shape.name} requires "
            f"{expected} outgoing edges, got {edge_count}"
        ]


def _always_function(*, extra: bool = False, second_in: bool = False) -> MIFunction:
    """An ALWAYS terminator whose never-taken edge leads to a trap."""
    function = MIFunction(container=None)
    source, dest, never, exit_block = (Block(parent=function) for _ in range(4))
    for block, name in zip(
        (source, dest, never, exit_block),
        ("source", "dest", "never", "exit"),
        strict=False,
    ):
        set_value_name(block, name)
    function.blocks.extend((source, dest, never, exit_block))
    _operation(source, ControlFlowShape.ALWAYS)
    source.add_successor(dest)
    source.add_successor(never)
    if second_in:
        _operation(dest, ControlFlowShape.JUMP)
        dest.add_successor(never)
    else:
        _operation(dest, ControlFlowShape.EXIT)
        dest.add_successor(exit_block)
    if extra:
        _operation(never, ControlFlowShape.NONE)
    _operation(never, ControlFlowShape.NORETURN)
    return function


def test_never_taken_edge_leads_to_a_lone_trap() -> None:
    assert not _errors(_always_function())
    assert _errors(_always_function(extra=True)) == [
        "Block ^source: Operation ALWAYS: the never-taken ALWAYS edge must lead "
        "to a block holding a trap and nothing else"
    ]
    assert _errors(_always_function(second_in=True)) == [
        "Block ^source: Operation ALWAYS: the never-taken ALWAYS edge must be "
        "its target's only edge in"
    ]


def test_exit_edge_must_target_function_exit() -> None:
    function = _function(ControlFlowShape.EXIT, 0)
    function.entry().add_successor(function.blocks[1])
    assert _errors(function) == [
        "Block ^source: Operation EXIT: EXIT edge must target the function's exit block"
    ]


@pytest.mark.parametrize(
    "shape, edge_count",
    [
        (ControlFlowShape.JUMP, 1),
        (ControlFlowShape.CONDITIONAL, 2),
        (ControlFlowShape.CONDITIONAL_FIXED, 2),
    ],
)
def test_branch_edge_must_not_target_function_exit(
    shape: ControlFlowShape, edge_count: int
) -> None:
    function = _function(shape, edge_count - 1)
    function.entry().add_successor(function.exit())
    assert _errors(function) == [
        f"Block ^source: Operation {shape.name}: {shape.name} edge must not "
        "target the function's exit block"
    ]


def test_state_argument_requires_a_state_value() -> None:
    function = _function(ControlFlowShape.JUMP, 0)
    source, dest, _ = function.blocks
    state = source.add_argument(type_state)
    register = source.add_argument(FixedRegisterResult(Register("r", 1, "r", {})))
    dest.add_argument(type_state)
    edge = source.add_successor(dest, (register,))
    assert _errors(function) == [
        "Block ^dest: BlockEdge operand 0: Expected state value to match block argument"
    ]
    edge.operands[0].set(state)
    assert not _errors(function)


def test_exit_block_cannot_have_outgoing_edges() -> None:
    function = _function(ControlFlowShape.EXIT, 1)
    function.exit().add_successor(function.entry())
    assert _errors(function) == ["Block ^exit: Exit block must have no outgoing edges"]


def test_empty_block_reports_error_without_accessing_terminator() -> None:
    function = _function(ControlFlowShape.JUMP, 1)
    function.entry().operations.clear()
    assert _errors(function) == ["Block ^source: Block should not be empty"]


def test_none_shape_cannot_end_a_block() -> None:
    function = _function(ControlFlowShape.NONE, 0)
    assert _errors(function) == [
        "Block ^source: Operation NONE: Last instruction in block is not a terminator"
    ]


_OPERANDS = """
func @f {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %l:x.gr64 = x.LEA64r [(#0,#1)] %d:x.gr64, %b:x.gr64
    %c:x.eflags = x.CMP64ri32 [7] %a:x.gr64
    %d:x.gr64, %f:x.eflags = x.SUB64ri32 [7] %a:x.gr64
    %t:state = x.MOV64mr [(#2)] %s:state, %a:x.gr64, %b:x.gr64
    x.RET64
    > ^exit %s, %l
  ^exit(%xs:state, %xr:x.rax):
}
"""


def _parsed_errors(source: str) -> list[str]:
    (function,) = parse_mir_fragment(StringIO(source))
    return _errors(function)


def test_operands_match_their_opcode() -> None:
    assert _parsed_errors(_OPERANDS) == []


@pytest.mark.parametrize(
    "old, new, expected",
    [
        # A value of another register bank: the SUB's flags as LEA base.
        (
            "[(#0,#1)] %d:x.gr64",
            "[(#0,#1)] %f:x.gr64",
            "value in EFLAGS read by an operand of x.gr64",
        ),
        # Constraints spelled on a use must be the opcode's.
        ("[7] %a:x.gr64\n", "[7] %a:x.eflags\n", "operand 0 (src1) must be in gr64"),
        (
            "[(#0,#1)] %d:x.gr64",
            "[(#0,#1)] %d:x.vr128",
            "operand 0 (src address) must be in gr64",
        ),
        (
            "%d:x.gr64, %f:x.eflags =",
            "%d:x.gr64, %f:x.gr64 =",
            "result 1 (EFLAGS) must be in eflags",
        ),
        (
            "x.CMP64ri32 [7] %a:x.gr64",
            "x.CMP64ri32 [7] %a:x.gr64, %b:x.gr64",
            "operand 1 is none the opcode describes",
        ),
        # A store goes on ordering what follows it.
        (
            "%t:state = x.MOV64mr [(#2)] %s:state, %a:x.gr64, %b:x.gr64\n",
            "x.MOV64mr [(#2)] %s:state, %a:x.gr64, %b:x.gr64\n",
            "missing result 0 (state)",
        ),
    ],
)
def test_operand_mismatches_are_reported(old: str, new: str, expected: str) -> None:
    assert old in _OPERANDS
    errors = _parsed_errors(_OPERANDS.replace(old, new, 1))
    assert any(expected in error for error in errors), errors


def test_operations_own_their_properties() -> None:
    source = _OPERANDS.replace(
        "    %c:x.eflags = x.CMP64ri32 [7] %a:x.gr64\n",
        "    %c:x.eflags = x.CMP64ri32 [7] %a:x.gr64\n"
        "    %e:x.eflags = x.CMP64ri32 [7] %b:x.gr64\n",
    )
    (function,) = parse_mir_fragment(StringIO(source))
    first, second = (
        op for op in function.entry().operations if op.name.name == "CMP64ri32"
    )
    assert _errors(function) == []
    # One object for both: a change to the immediate of one in place
    # would change the other too.
    second.properties = first.properties
    assert _errors(function) == [
        "Block ^entry: x.CMP64ri32 shares its properties object with "
        "x.CMP64ri32 in ^entry"
    ]
