"""x87 classification uses registered opcode objects, not their text names."""

from __future__ import annotations

from copy import copy

import pytest

from ir.ir import Operation
from mir.mioperation import MIOperationName
from x86 import fp80, fp80_call, fp80_regions
from x86.gen.instructions import (
    I_FCOMPP,
    X87_STACK_BARRIERS,
    I_CALL64m,
    I_CALL64m_INVOKE,
    I_CALL64pcrel32,
    I_CALL64pcrel32_INVOKE,
    I_CALL64r,
    I_CALL64r_INVOKE,
    I_FLDCW16m,
    I_INC32r,
    I_MOVAPSrr,
    I_VMOVSDrm_alt,
)
from x86.loop_alignment import _MEMORY_BOUNDS, _REGISTER_BOUNDS


@pytest.mark.parametrize(
    "native",
    (
        I_CALL64pcrel32,
        I_CALL64r,
        I_CALL64m,
        I_CALL64pcrel32_INVOKE,
        I_CALL64r_INVOKE,
        I_CALL64m_INVOKE,
    ),
)
@pytest.mark.parametrize("layout", (((0, 80),), ((0, 32), (1, 64)), ((37, 80),)))
def test_registered_call_roundtrip(
    native: MIOperationName, layout: tuple[tuple[int, int], ...]
) -> None:
    opcode = fp80_call.opcode(native, layout)
    assert opcode is fp80_call.opcode(native, layout)
    assert fp80_call.lookup(opcode.name) is opcode
    assert fp80_call.is_call(opcode)
    assert not fp80_call.is_call(native)
    assert fp80_regions._barrier(Operation(name=opcode))


def test_call_classification_requires_registered_identity() -> None:
    opcode = fp80_call.opcode(I_CALL64pcrel32, ((0, 80),))
    unregistered = copy(opcode)
    assert unregistered is not opcode
    assert not fp80_call.is_call(unregistered)
    assert fp80_call.lookup(unregistered.name) is opcode


@pytest.mark.parametrize(
    "text",
    (
        "CALL64pcrel32",
        "X87_CALL__JMP_1__0F80",
        "X87_CALL__CALL64pcrel32",
        "X87_CALL__CALL64pcrel32__-1F80",
        "X87_CALL__CALL64pcrel32__0F16",
        "X87_CALL__CALL64pcrel32__0F80_1F80_2F80",
        "X87_CALL__CALL64pcrel32__junk",
    ),
)
def test_invalid_serialized_call_names(text: str) -> None:
    assert fp80_call.lookup(text) is None


def test_native_x87_barriers_and_loop_bounds_use_opcode_objects() -> None:
    assert I_FLDCW16m in X87_STACK_BARRIERS
    assert I_FCOMPP in X87_STACK_BARRIERS
    assert I_MOVAPSrr not in X87_STACK_BARRIERS
    assert fp80_regions._barrier(Operation(name=I_FLDCW16m))
    assert fp80_regions._barrier(Operation(name=fp80.SQRT80))
    assert not fp80_regions._barrier(Operation(name=I_MOVAPSrr))
    assert _REGISTER_BOUNDS[I_INC32r] == (2, 3)
    assert _MEMORY_BOUNDS[I_VMOVSDrm_alt] == (4, 6)
    assert all(isinstance(opcode, MIOperationName) for opcode in _REGISTER_BOUNDS)
    assert all(isinstance(opcode, MIOperationName) for opcode in _MEMORY_BOUNDS)
