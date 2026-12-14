"""SysV argument and result locations of x86/calling_convention.py, checked
against what llc assigns."""

from __future__ import annotations

import pytest

from isel.calling_convention import CallingConvention, StackBlock
from llvm_ir.attributes import Attribute
from llvm_ir.calling_convention import (
    COLD,
    FAST,
    PRESERVE_MOST,
    PRESERVE_NONE,
    X86_64_SYSV,
    C,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_void,
    typ_x86_fp80,
)
from x86.calling_convention import (
    ByvalArgument,
    aggregate_members,
    boundary_members,
    decide_calling_conv,
    memory_arguments,
    memory_pieces,
)
from x86.gen.registers import (
    R_R8,
    R_R9,
    R_R11,
    R_R12,
    R_R13,
    R_R14,
    R_R15,
    R_RAX,
    R_RBP,
    R_RBX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_RSP,
    R_XMM0,
    R_XMM1,
    R_XMM2,
    R_YMM0,
    R_YMM1,
    R_YMM2,
    R_ZMM0,
    R_ZMM1,
    R_ZMM3,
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


def test_nested_aggregates_pass_as_their_scalars() -> None:
    pair = StructType((typ_float, ptr))
    assert aggregate_members(StructType((i64, ArrayType(pair, 2), i64))) == (
        i64,
        typ_float,
        ptr,
        typ_float,
        ptr,
        i64,
    )
    assert aggregate_members(StructType((StructType(()), i64))) == (i64,)
    assert aggregate_members(StructType((typ_float, IntegerType(128)))) == (
        typ_float,
        i64,
        i64,
    )
    with pytest.raises(ValueError, match="aggregate"):
        aggregate_members(StructType((StructType((IntegerType(192),)), i64)))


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
v8i64 = VectorType(i64, 8)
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


def test_wide_vectors_and_masks_pass_in_zmm_registers() -> None:
    """llc 23 with AVX-512: one ZMM register each, a mask in the vector of
    its promoted lanes, `<8 x i1>` as `<8 x i16>`."""
    v8i1, v64i1 = VectorType(IntegerType(1), 8), VectorType(IntegerType(1), 64)
    convention = decide_calling_conv(
        FunctionType(v8i64, (v8i1, v8i64, v4i64, v64i1), False),
        for_call=False,
        vector_bits=512,
    )
    assert convention.argument_locations == [R_XMM0, R_ZMM1, R_YMM2, R_ZMM3]
    assert convention.return_values == [R_ZMM0]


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
        ((v4i64,) * 9, 256, "aligned to its size"),
        ((v8i64,) * 9, 512, "aligned to its size"),
    ],
)
def test_unsupported_wide_vector_boundaries_are_rejected(
    types: tuple[VectorType, ...], vector_bits: int, message: str
) -> None:
    """LLVM passes one past the eighth register in a slot aligned to its
    size."""
    with pytest.raises(ValueError, match=message):
        decide_calling_conv(
            FunctionType(typ_void, types, False), for_call=True, vector_bits=vector_bits
        )


# preserve_none, as llc 23 -O2 assigns it (test/x86/calls/preserve_none.ll).
PRESERVE_NONE_REGISTERS = [
    R_R12,
    R_R13,
    R_R14,
    R_R15,
    R_RDI,
    R_RSI,
    R_RDX,
    R_RCX,
    R_R8,
    R_R9,
    R_R11,
    R_RAX,
]


def _preserve_none(
    *types: Type, result: Type = i64, for_call: bool = False
) -> CallingConvention:
    return decide_calling_conv(
        FunctionType(result, types, False),
        for_call=for_call,
        convention=PRESERVE_NONE,
    )


def test_preserve_none_integers_take_its_twelve_registers_then_the_stack() -> None:
    convention = _preserve_none(*(i64,) * 6, ptr, *(i32,) * 7)
    assert convention.argument_locations == [*PRESERVE_NONE_REGISTERS, 0, 8]


@pytest.mark.parametrize(
    "types,locations",
    [
        # Narrower integers take C's registers: the first one still free.
        ((IntegerType(8), IntegerType(16), i32, ptr), [R_RDI, R_RSI, R_R12, R_R13]),
        (
            (*(i64,) * 5, IntegerType(8), i64),
            [*PRESERVE_NONE_REGISTERS[:5], R_RSI, R_RDX],
        ),
        (
            (*(IntegerType(8),) * 7, i64),
            [R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9, 0, R_R12],
        ),
        # An i128's words each take a register; on the stack, a 16-byte block.
        ((i64, IntegerType(128)), [R_R12, R_R13, R_R14]),
        ((*(i64,) * 13, IntegerType(128)), [*PRESERVE_NONE_REGISTERS, 0, 16, 24]),
        # Floating point and vectors as C, the integers apart.
        (
            (typ_double, typ_float, VectorType(typ_float, 4), i64),
            [R_XMM0, R_XMM1, R_XMM2, R_R12],
        ),
        ((StructType((i64, i64)), ArrayType(i32, 2)), [R_R12, R_R13, R_R14, R_R15]),
    ],
)
def test_preserve_none_assignment(
    types: tuple[Type, ...], locations: list[object]
) -> None:
    assert _preserve_none(*types).argument_locations == locations


def test_preserve_none_hidden_result_pointer_takes_r12() -> None:
    convention = _preserve_none(i64, result=StructType((i64,) * 4))
    assert convention.return_pointer
    assert convention.argument_locations == [R_R12, R_R13]
    assert convention.return_values == [R_RAX]


_v2f64 = VectorType(typ_double, 2)


@pytest.mark.parametrize(
    ("members", "c", "fast"),
    [
        ((typ_double,) * 3, "XMM0 XMM1 ST0", "XMM0 XMM1 XMM2"),
        ((typ_float,) * 4, "XMM0 XMM1 ST0 ST1", "XMM0 XMM1 XMM2 ST0"),
        ((typ_double,) * 5, "memory", "XMM0 XMM1 XMM2 ST0 ST1"),
        ((typ_half,) * 3, "XMM0 XMM1 XMM2", "XMM0 XMM1 XMM2"),
        ((typ_bfloat,) * 4, "memory", "memory"),
        ((_v2f64,) * 4, "XMM0 XMM1 XMM2 XMM3", "XMM0 XMM1 XMM2 XMM3"),
        ((_v2f64,) * 5, "memory", "memory"),
        ((typ_double, _v2f64, typ_double), "XMM0 XMM1 ST0", "XMM0 XMM1 XMM2"),
        ((typ_double, typ_double, typ_half), "XMM0 XMM1 XMM2", "XMM0 XMM1 XMM2"),
        ((typ_x86_fp80, *(typ_double,) * 3), "ST0 XMM0 XMM1 ST1", "ST0 XMM0 XMM1 XMM2"),
        ((i64, typ_double, i64, i64), "RAX XMM0 RDX RCX", "RAX XMM0 RDX RCX"),
    ],
)
def test_result_members_take_the_first_free_register(
    members: tuple[Type, ...], c: str, fast: str
) -> None:
    """As llc 23.1 returns them; fastcc has one more register for a float or
    double, a vector may go up to XMM3 in either."""
    for convention, expected in ((C, c), (FAST, fast)):
        result = decide_calling_conv(
            FunctionType(StructType(members), (), False),
            for_call=False,
            convention=convention,
        )
        registers = " ".join(str(r.name) for r in result.return_values)
        assert ("memory" if result.return_pointer else registers) == expected


@pytest.mark.parametrize("for_call", [False, True])
def test_variadic_functions_refuse_wide_vectors(for_call: bool) -> None:
    """LLVM puts them on the stack, aligned to their size; a vector of 128
    bits goes into its register."""
    with pytest.raises(ValueError, match="variadic function"):
        decide_calling_conv(
            FunctionType(typ_void, (v4i64,), True),
            for_call=for_call,
            argument_types=(v4i64,),
            vector_bits=256,
        )
    decide_calling_conv(
        FunctionType(typ_void, (VectorType(i64, 2),), True),
        for_call=for_call,
        argument_types=(VectorType(i64, 2),),
        vector_bits=256,
    )


@pytest.mark.parametrize(
    ("typ", "narrow", "avx", "wide"),
    [
        (VectorType(i64, 1), "i64", "i64", "i64"),
        (VectorType(ptr, 1), "ptr", "ptr", "ptr"),
        (VectorType(typ_float, 2), "4xfloat", "4xfloat", "4xfloat"),
        (VectorType(typ_float, 3), "4xfloat", "4xfloat", "4xfloat"),
        (VectorType(IntegerType(8), 2), "16xi8", "16xi8", "16xi8"),
        (VectorType(IntegerType(8), 3), "i8 " * 3, "i8 " * 3, "i8 " * 3),
        (VectorType(IntegerType(16), 3), "i16 " * 3, "i16 " * 3, "i16 " * 3),
        (VectorType(IntegerType(16), 6), "8xi16", "8xi16", "8xi16"),
        (VectorType(typ_half, 1), "8xhalf", "8xhalf", "8xhalf"),
        (VectorType(typ_half, 3), "8xhalf", "8xhalf", "8xhalf"),
        (VectorType(i64, 3), "i64 " * 3, "4xi64", "4xi64"),
        (VectorType(typ_float, 8), "4xfloat " * 2, "8xfloat", "8xfloat"),
        (VectorType(typ_float, 12), "float " * 12, "float " * 12, "16xfloat"),
        (VectorType(typ_float, 16), "4xfloat " * 4, "8xfloat " * 2, "16xfloat"),
        (VectorType(typ_float, 32), "4xfloat " * 8, "8xfloat " * 4, "16xfloat " * 2),
        (VectorType(IntegerType(1), 1), "i1", "i1", "i1"),
        (VectorType(IntegerType(1), 3), "i1 " * 3, "i1 " * 3, "i1 " * 3),
        (VectorType(IntegerType(1), 4), "4xi32", "4xi32", "4xi32"),
        (VectorType(IntegerType(1), 32), "i1 " * 32, "32xi8", "32xi8"),
    ],
)
def test_vectors_pass_as_llc_takes_them_apart(
    typ: VectorType, narrow: str, avx: str, wide: str
) -> None:
    """As llc 23.1 -mcpu=x86-64, x86-64-v3 and x86-64-v4 pass and return each,
    alone and as the member of a struct."""
    for bits, expected in ((128, narrow), (256, avx), (512, wide)):
        for whole in (typ, StructType((typ,))):
            members = boundary_members(whole, bits)
            assert " ".join(map(_short, members)) == expected.strip()


def _short(typ: Type) -> str:
    if isinstance(typ, VectorType):
        return f"{typ.num_elements}x{_short(typ.element_type)}"
    if isinstance(typ, IntegerType):
        return f"i{typ.bits}"
    names = {typ_half: "half", typ_float: "float", typ_double: "double", ptr: "ptr"}
    return names[typ]


def test_vectors_of_odd_lanes_are_refused() -> None:
    with pytest.raises(ValueError, match="Unsupported vector"):
        boundary_members(VectorType(IntegerType(7), 4))


def test_results_in_memory_have_the_bytes_of_their_members() -> None:
    typ = StructType(
        (
            typ_half,
            IntegerType(24),
            IntegerType(1),
            IntegerType(96),
            VectorType(typ_float, 2),
            VectorType(typ_float, 7),
            VectorType(IntegerType(8), 3),
            VectorType(IntegerType(1), 4),
            VectorType(ptr, 3),
        )
    )
    layout = DataLayout("e-m:e-i64:64-i128:128-f80:128-n8:16:32:64-S128")
    assert [(at, _short(piece)) for at, piece in memory_pieces(typ, layout)] == [
        (0, "i16"),
        (4, "i16"),
        (6, "i8"),
        (8, "i8"),
        (16, "i64"),
        (24, "i32"),
        (32, "double"),
        (64, "4xfloat"),
        (80, "double"),
        (88, "float"),
        (96, "i16"),
        (98, "i8"),
        (100, "i8"),
        (128, "2xptr"),
        (144, "ptr"),
    ]


def test_preserve_none_saves_rbp_alone() -> None:
    assert _preserve_none().callee_saves == [R_RSP, R_RBP]
    clobbers = _preserve_none(for_call=True).clobbers
    for register in (R_RBX, R_R12, R_R13, R_R14, R_R15, R_RAX, R_R11):
        assert clobbers & register.register_units
    for register in (R_RBP, R_RSP):
        assert not clobbers & register.register_units


def test_preserve_none_refuses_an_i128_split_between_rax_and_the_stack() -> None:
    with pytest.raises(ValueError, match="split between RAX and the stack"):
        _preserve_none(*(i64,) * 11, IntegerType(128))


@pytest.mark.parametrize(
    "convention,for_call,accepted",
    [
        (FAST, False, True),
        (X86_64_SYSV, False, True),
        (COLD, True, True),
        (COLD, False, False),
        (PRESERVE_MOST, False, False),
        (10, True, False),  # ghccc
        (18, False, False),  # tailcc pops its stack arguments
    ],
)
def test_conventions_other_than_c(
    convention: int, for_call: bool, accepted: bool
) -> None:
    function_type = FunctionType(i64, (i64,), False)
    if accepted:
        result = decide_calling_conv(
            function_type, for_call=for_call, convention=convention
        )
        assert result.argument_locations == [R_RDI]
    else:
        with pytest.raises(ValueError, match="Unsupported calling convention"):
            decide_calling_conv(function_type, for_call=for_call, convention=convention)
