"""Edge moves run before the terminator, so they cannot move what it defines."""

from __future__ import annotations

import pytest

from ir.ir import Operation, Value
from mir.mioperation import RegisterClassResult
from mir.registers import Register
from regalloc.context import AllocState, Transfer
from regalloc.reconcile import reconcile_edge
from test.unit.test_reconcile import CLS, R0, R1, STUB_OP, Trace, _context, _operand


def _terminator_result(terminator: Operation, register: Register) -> Value:
    constraint = RegisterClassResult(CLS)
    constraint._register = register
    return terminator.add_result(constraint)


def _reconcile(argument_register: Register) -> list[str]:
    trace = Trace()
    ctx = _context(trace)
    terminator = Operation(STUB_OP)
    result = _terminator_result(terminator, R0)
    argument: Value = trace.value("argument", argument_register)
    reconcile_edge(
        ctx,
        AllocState(register={result: R0}),
        AllocState(register={argument: argument_register}),
        [Transfer(result, argument, _operand(result))],
        terminator,
    )
    return trace.emitted


def test_terminator_result_in_place_needs_no_code() -> None:
    assert not _reconcile(R0)


def test_terminator_result_cannot_be_moved_before_its_definition() -> None:
    with pytest.raises(AssertionError):
        _reconcile(R1)
