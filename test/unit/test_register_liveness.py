from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, Value
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import step_backward
from target.registers import Register

LOW = Register("low", 1, "low", {})
HIGH = Register("high", 2, "high", {})
PAIR = Register("pair", 3, "pair", {})
OTHER = Register("other", 4, "other", {})


@dataclass(slots=True)
class ClobberProperties(MIOperationProperties):
    clobbers: int = 0


def _operation(clobbers: int = 0) -> Operation:
    opcode = mioperation_name("op", "", ClobberProperties, (MI_CLOBBERS,))
    return Operation(opcode, None, ClobberProperties(clobbers=clobbers))


def _read(operation: Operation, register: Register) -> None:
    add_mi_operand(
        operation, FixedRegisterOperand(register), Value(FixedRegisterResult(register))
    )


def test_unused_write_kills_only_its_units() -> None:
    operation = _operation()
    operation.add_result(FixedRegisterResult(LOW))
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 6


def test_overlapping_read_is_added_after_writes() -> None:
    operation = _operation()
    operation.add_result(FixedRegisterResult(PAIR))
    _read(operation, LOW)
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 5


def test_clobbers_kill_crossing_values_but_keep_arguments() -> None:
    operation = _operation(PAIR.register_units)
    operation.add_result(FixedRegisterResult(OTHER))
    _read(operation, HIGH)
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 2


def test_backward_walk_tracks_definitions_and_reads() -> None:
    define = _operation()
    define.add_result(FixedRegisterResult(PAIR))
    use = _operation()
    _read(use, LOW)
    live = step_backward(use, OTHER.register_units)
    assert live == LOW.register_units | OTHER.register_units
    live = step_backward(define, live)
    assert live == OTHER.register_units
