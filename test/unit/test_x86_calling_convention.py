"""SysV argument and result locations of x86/calling_convention.py, checked
against what llc assigns."""

from __future__ import annotations

import pytest

from isel.calling_convention import StackBlock
from llvm_ir.attributes import Attribute
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    VectorType,
    typ_double,
    typ_float,
    typ_void,
)
from x86.calling_convention import (
    ByvalArgument,
    aggregate_members,
    decide_calling_conv,
    memory_arguments,
)
from x86.gen.registers import (
    R_R8,
    R_R9,
    R_RAX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_XMM1,
    R_XMM2,
    R_YMM0,
    R_YMM1,
)

i32 = IntegerType(32)
i64 = IntegerType(64)
ptr = PointerType(0)


@pytest.mark.parametrize("alignment", [4, 8, 16, 32])
def test_byval_source_alignment_is_not_raised_to_destination_alignment(
    alignment: int,
) -> None:
    attrs = (Attribute("byval", ArrayType(i32, 8)), Attribute("align", alignment))
    memory = memory_arguments((attrs,), DataLayout())[0]
    assert memory is not None
    assert memory.source_alignment == alignment
    assert memory.align == max(alignment, 8)


@pytest.mark.parametrize(
    "typ,alignment",
    [
        (ArrayType(i32, 8), 4),
        (ArrayType(IntegerType(8), 32), 1),
        (VectorType(i32, 4), 16),
    ],
)
def test_byval_without_explicit_alignment_keeps_its_type_alignment(
    typ: ArrayType | VectorType, alignment: int
) -> None:
    memory = memory_arguments(((Attribute("byval", typ),),), DataLayout())[0]
    assert memory is not None
    assert memory.source_alignment == alignment
    assert memory.align == max(alignment, 8)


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


def test_nested_aggregates_are_refused() -> None:
    with pytest.raises(ValueError, match="aggregate"):
        aggregate_members(StructType((StructType((i64,)), i64)))


def test_integers_wider_than_128_bits_pass_as_llc_passes_them() -> None:
    # (i64, i64, i64, i256, i160) -> i192: the parts of a store size, each
    # like an i64, the i256 straddling R9 and the stack; three parts return
    # in registers.
    convention = decide_calling_conv(
        FunctionType(
            IntegerType(192), (i64, i64, i64, IntegerType(256), IntegerType(160)), False
        ),
        for_call=True,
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
        24,
    ]
    assert convention.return_values == [R_RAX, R_RDX, R_RCX]
    assert not convention.return_pointer
    assert aggregate_members(IntegerType(257)) == (i64,) * 5


def test_results_of_more_than_three_parts_go_to_memory() -> None:
    convention = decide_calling_conv(
        FunctionType(IntegerType(256), (i64,), False), for_call=False
    )
    assert convention.return_pointer
    assert convention.argument_locations == [R_RDI, R_RSI]
    assert convention.return_values == [R_RAX]


v4i64 = VectorType(i64, 4)
v2i64 = VectorType(i64, 2)


def test_wide_vectors_take_ymm_registers_in_turn_with_avx() -> None:
    """llc 23 with AVX: `mixed(i64, <8 x float>, double, i32, <4 x float>)`
    takes RDI, YMM0, XMM1, ESI, XMM2; a vector of 256 bits returns in YMM0."""
    convention = decide_calling_conv(
        FunctionType(
            v4i64,
            (i64, VectorType(typ_float, 8), typ_double, i32, VectorType(typ_float, 4)),
            False,
        ),
        for_call=False,
        vector_bits=256,
    )
    assert convention.argument_locations == [R_RDI, R_YMM0, R_XMM1, R_RSI, R_XMM2]
    assert convention.return_values == [R_YMM0]
    second = decide_calling_conv(
        FunctionType(v4i64, (v4i64, v4i64), False), for_call=True, vector_bits=256
    )
    assert second.argument_locations == [R_YMM0, R_YMM1]


def test_vectors_past_the_eighth_register_take_16_byte_slots() -> None:
    """llc 23: the ninth and tenth `<2 x i64>` at 0 and 16 on the stack, a
    double after them in an 8-byte slot."""
    convention = decide_calling_conv(
        FunctionType(v2i64, (v2i64,) * 10 + (typ_double,), False), for_call=True
    )
    assert convention.argument_locations[8:] == [
        StackBlock(0, 16, 16),
        StackBlock(16, 16, 16),
        32,
    ]


@pytest.mark.parametrize(
    ("types", "vector_bits", "message"),
    [
        ((v4i64,), 128, "without AVX"),
        ((VectorType(i64, 8),), 256, "wider than a YMM register"),
        ((v4i64,) * 9, 256, "32-byte aligned area"),
    ],
)
def test_unsupported_wide_vector_boundaries_are_rejected(
    types: tuple[VectorType, ...], vector_bits: int, message: str
) -> None:
    """Without AVX LLVM passes a vector of 256 bits in XMM halves, a wider
    one in the registers it fills, and one past the eighth register in a
    32-byte aligned slot: none of these yet."""
    with pytest.raises(ValueError, match=message):
        decide_calling_conv(
            FunctionType(typ_void, types, False), for_call=True, vector_bits=vector_bits
        )
