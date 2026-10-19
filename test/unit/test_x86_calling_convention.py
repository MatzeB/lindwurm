"""SysV argument and result locations of x86/calling_convention.py, checked
against what llc assigns."""

from __future__ import annotations

import pytest

from isel.calling_convention import StackBlock
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    typ_double,
    typ_void,
)
from x86.calling_convention import (
    ByvalArgument,
    aggregate_members,
    decide_calling_conv,
)
from x86.gen.registers import R_R8, R_R9, R_RAX, R_RCX, R_RDI, R_RDX, R_RSI

i32 = IntegerType(32)
i64 = IntegerType(64)
ptr = PointerType(0)


def test_byval_takes_no_register_and_aligns_its_block() -> None:
    # (i64, ptr byval({i32 x 3}) align 4, ptr byval({i64, i64}) align 16, i64)
    convention = decide_calling_conv(
        FunctionType(i64, (i64, ptr, i64, ptr, i64), False),
        for_call=True,
        byval=(None, ByvalArgument(12, 8), None, ByvalArgument(16, 16), None),
    )
    assert convention.argument_locations == [
        R_RDI,
        StackBlock(0, 12, 8),
        R_RSI,
        StackBlock(16, 16, 16),
        R_RDX,
    ]
    assert convention.stack_end() == 32


def test_aggregates_split_into_members_and_spill_whole() -> None:
    pair = StructType((i64, i64))
    convention = decide_calling_conv(
        FunctionType(i64, (pair, ArrayType(i32, 2), i64, i64, i64, pair), False),
        for_call=False,
    )
    assert convention.argument_locations == [
        R_RDI,
        R_RSI,
        R_RDX,
        R_RCX,
        R_R8,
        R_R9,
        0,
        8,
        16,
    ]


def test_results_too_large_for_registers_go_to_memory() -> None:
    four = StructType((i64, i64, i64, i64))
    convention = decide_calling_conv(FunctionType(four, (i64,), False), for_call=True)
    assert convention.return_pointer
    assert convention.argument_locations == [R_RDI, R_RSI]
    assert convention.return_values == [R_RAX]
    three = StructType((i64, i64, i64))
    convention = decide_calling_conv(FunctionType(three, (), False), for_call=True)
    assert not convention.return_pointer
    assert convention.return_values == [R_RAX, R_RDX, R_RCX]


def test_sret_definitions_return_the_pointer() -> None:
    convention = decide_calling_conv(
        FunctionType(typ_void, (ptr,), False), for_call=False, returns_sret=True
    )
    assert convention.return_values == [R_RAX]


def test_x87_results_and_nested_aggregates_are_refused() -> None:
    # llc returns a third and fourth double in ST0 and ST1.
    with pytest.raises(ValueError, match="x87"):
        decide_calling_conv(
            FunctionType(StructType((typ_double,) * 3), (), False), for_call=True
        )
    with pytest.raises(ValueError, match="aggregate"):
        aggregate_members(StructType((StructType((i64,)), i64)))
