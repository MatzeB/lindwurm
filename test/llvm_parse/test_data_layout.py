from __future__ import annotations

import re
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_ir.data_layout import DataLayout, LayoutError, StructLayout
from llvm_ir.types import (
    ArrayType,
    ByteType,
    FunctionType,
    IdentifiedStructType,
    IntegerType,
    PointerType,
    StructType,
    TargetExtType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_label,
    typ_metadata,
    typ_ppc_fp128,
    typ_token,
    typ_void,
    typ_x86_fp80,
)
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module


@pytest.mark.parametrize(
    "type,store,alloc,alignment",
    [
        (IntegerType(1), 1, 1, 1),
        (IntegerType(7), 1, 1, 1),
        (IntegerType(8), 1, 1, 1),
        (IntegerType(9), 2, 2, 2),
        (IntegerType(24), 3, 4, 4),
        (IntegerType(64), 8, 8, 4),
        (IntegerType(65), 9, 12, 4),
        (IntegerType(128), 16, 16, 4),
        (ByteType(24), 3, 4, 4),
        (PointerType(0), 8, 8, 8),
        (typ_half, 2, 2, 2),
        (typ_bfloat, 2, 2, 2),
        (typ_float, 4, 4, 4),
        (typ_double, 8, 8, 8),
        (typ_x86_fp80, 10, 16, 16),
        (typ_fp128, 16, 16, 16),
        (typ_ppc_fp128, 16, 16, 16),
        (ArrayType(IntegerType(24), 3), 12, 12, 4),
        (ArrayType(IntegerType(64), 0), 0, 0, 4),
        (VectorType(IntegerType(1), 3), 1, 1, 1),
        (VectorType(IntegerType(1), 9), 2, 2, 2),
        (VectorType(IntegerType(24), 3), 9, 16, 16),
        (VectorType(IntegerType(32), 3), 12, 16, 16),
        (VectorType(PointerType(0), 2), 16, 16, 16),
    ],
)
def test_default_layout(type: Type, store: int, alloc: int, alignment: int) -> None:
    layout = DataLayout()
    assert layout.store_size(type) == store
    assert layout.alloc_size(type) == alloc
    assert layout.abi_alignment(type) == alignment


def test_alignment_overrides_and_integer_fallback() -> None:
    layout = DataLayout("i64:64:128-i128:128-f80:32-v96:32:64")
    assert layout.abi_alignment(IntegerType(48)) == 8
    assert layout.abi_alignment(IntegerType(65)) == 16
    assert layout.abi_alignment(IntegerType(256)) == 16
    assert layout.store_size(typ_x86_fp80) == 10
    assert layout.alloc_size(typ_x86_fp80) == 12
    assert layout.abi_alignment(typ_x86_fp80) == 4
    vector = VectorType(IntegerType(32), 3)
    assert layout.abi_alignment(vector) == 4
    assert layout.alloc_size(vector) == 12
    # Later specifications replace earlier ones, without mutating defaults.
    assert DataLayout("i64:64-i64:32").abi_alignment(IntegerType(64)) == 4
    assert DataLayout().abi_alignment(IntegerType(64)) == 4


def test_pointer_address_spaces_and_index_widths() -> None:
    layout = DataLayout("p:32:32-p3:128:64:128:32")
    assert layout.pointer_size_bits() == 32
    assert layout.index_size_bits() == 32
    assert layout.store_size(PointerType(0)) == 4
    assert layout.abi_alignment(PointerType(0)) == 4
    assert layout.pointer_size_bits(3) == 128
    assert layout.index_size_bits(3) == 32
    assert layout.store_size(PointerType(3)) == 16
    assert layout.abi_alignment(PointerType(3)) == 8
    # An unspecified address space inherits all of p0's properties.
    assert layout.pointer_size_bits(7) == 32
    assert layout.index_size_bits(7) == 32
    assert layout.alloc_size(PointerType(7)) == 4


def test_vector_element_alignment() -> None:
    layout = DataLayout("ve-v128:128")
    assert layout.abi_alignment(VectorType(IntegerType(32), 3)) == 4
    assert layout.alloc_size(VectorType(IntegerType(32), 3)) == 12
    assert layout.abi_alignment(VectorType(IntegerType(32), 4)) == 16


def test_struct_padding_and_array_stride() -> None:
    layout = DataLayout("i64:64")
    struct = StructType((IntegerType(8), IntegerType(64), IntegerType(8)))
    assert layout.struct_layout(struct) == StructLayout(24, 8, (0, 8, 16))
    assert layout.store_size(struct) == 24
    assert layout.alloc_size(ArrayType(struct, 3)) == 72
    nested = StructType((IntegerType(8), struct, IntegerType(8)))
    assert layout.struct_layout(nested) == StructLayout(40, 8, (0, 8, 32))


def test_packed_struct_keeps_field_allocation_padding() -> None:
    layout = DataLayout("i64:64")
    packed = StructType((IntegerType(8), IntegerType(64)), packed=True)
    assert layout.struct_layout(packed) == StructLayout(9, 1, (0, 1))
    assert layout.abi_alignment(packed) == 1
    padded_field = StructType((IntegerType(24), IntegerType(8)), packed=True)
    assert layout.struct_layout(padded_field) == StructLayout(5, 1, (0, 4))
    assert layout.alloc_size(ArrayType(padded_field, 2)) == 10


def test_aggregate_alignment_does_not_change_field_offsets() -> None:
    layout = DataLayout("a:64:128")
    struct = StructType((IntegerType(8), IntegerType(32)))
    tiny = StructType((IntegerType(8),))
    assert layout.struct_layout(struct) == StructLayout(8, 4, (0, 4))
    assert layout.struct_layout(tiny) == StructLayout(1, 1, (0,))
    assert layout.store_size(tiny) == 1
    assert layout.alloc_size(tiny) == 8
    assert layout.abi_alignment(tiny) == 8
    assert layout.alloc_size(ArrayType(tiny, 2)) == 16
    # The aggregate override applies to structs, not arrays or packed structs.
    assert layout.abi_alignment(ArrayType(IntegerType(8), 2)) == 1
    packed = StructType((IntegerType(8),), packed=True)
    assert layout.alloc_size(packed) == 1
    assert layout.abi_alignment(packed) == 1


def test_empty_structs_and_zero_length_members() -> None:
    layout = DataLayout()
    empty = StructType(())
    assert layout.struct_layout(empty) == StructLayout(0, 1, ())
    assert layout.alloc_size(empty) == 0
    struct = StructType((IntegerType(8), ArrayType(IntegerType(32), 0)))
    assert layout.struct_layout(struct) == StructLayout(4, 4, (0, 4))
    assert DataLayout("a:128").abi_alignment(empty) == 16
    assert DataLayout("a:128").alloc_size(empty) == 0


def test_an_opaque_struct_gets_a_layout_with_its_body() -> None:
    layout = DataLayout("i64:64")
    node = IdentifiedStructType("node")
    array = ArrayType(node, 2)
    with pytest.raises(LayoutError, match="Opaque"):
        layout.alloc_size(array)
    node.set_body((IntegerType(8), PointerType(0)))
    assert layout.struct_layout(node) == StructLayout(16, 8, (0, 8))
    assert layout.alloc_size(array) == 32


def test_recursive_by_value_struct_is_rejected() -> None:
    first = IdentifiedStructType("first")
    second = IdentifiedStructType("second")
    first.set_body((second,))
    second.set_body((ArrayType(first, 1),))
    with pytest.raises(LayoutError, match="Recursive by-value"):
        DataLayout().struct_layout(first)


@pytest.mark.parametrize(
    "type",
    [
        typ_void,
        typ_label,
        typ_metadata,
        typ_token,
        FunctionType(typ_void, (), False),
        TargetExtType("unknown", (), ()),
        VectorType(IntegerType(32), 4, scalable=True),
        StructType((VectorType(IntegerType(32), 4, scalable=True),)),
        ArrayType(IdentifiedStructType("opaque"), 0),
    ],
)
def test_types_without_a_supported_fixed_layout(type: Type) -> None:
    layout = DataLayout()
    for query in (layout.store_size, layout.alloc_size, layout.abi_alignment):
        with pytest.raises(LayoutError):
            query(type)


@pytest.mark.parametrize(
    "specification",
    [
        "e-",
        "-e",
        "e--i64:64",
        "unknown",
        "eextra",
        "i0:8",
        "i8:16",
        "i32:24",
        "i32:4",
        "i32:0",
        "i32:64:32",
        "i32:32:",
        "i32:32:32:32",
        "i32:65536",
        "i16777216:8",
        "a1:8",
        "a:8:0",
        "p:0:8",
        "p:64:64::32",
        "p:32:32:32:64",
        "p-1:64:64",
        "p16777216:64:64",
        "p:64",
        "n0",
        "ni:0",
        "S24",
        "P16777216",
        "Fq32",
        "m:unknown",
        "pe:128:128",
        b"\xff",
    ],
)
def test_invalid_or_unsupported_specification(specification: bytes | str) -> None:
    with pytest.raises(LayoutError):
        DataLayout(specification)


def test_module_snapshot_and_roundtrip() -> None:
    specification = b"E-m:e-p:32:32-i64:64-n8:16:32-S128-P1-G2-A3-Fi32-ni:4"
    module = parse(StringIO(f'target datalayout = "{specification.decode()}"\n'))
    assert module is not None
    layout = module.data_layout
    assert not layout.little_endian
    assert layout.stack_alignment == 16
    assert layout.program_address_space == 1
    assert layout.globals_address_space == 2
    assert layout.alloca_address_space == 3
    assert layout.alloc_size(PointerType(0)) == 4
    output = StringIO()
    print_module(print_context(output, module), module)
    assert specification.decode() in output.getvalue()
    assert module.data_layout.specification == specification
    module.data_layout = DataLayout()
    assert module.data_layout.alloc_size(PointerType(0)) == 8
    assert layout.alloc_size(PointerType(0)) == 4


@pytest.mark.parametrize("layout_first", [False, True])
@pytest.mark.parametrize("specification", ["e-p:64:64", "unsupported"])
def test_target_resolver_runs_before_address_space_defaults(
    layout_first: bool, specification: str
) -> None:
    headers = [
        'target triple = "input-triple"\n',
        f'target datalayout = "{specification}"\n',
    ]
    if layout_first:
        headers.reverse()
    calls: list[tuple[bytes, bytes]] = []
    resolved = DataLayout(b"E-P1-G2-A3-p:32:32")

    def resolve(triple: bytes, layout: bytes) -> tuple[bytes, DataLayout]:
        calls.append((triple, layout))
        return b"resolved-triple", resolved

    source = """@g = addrspace("G") global i8 0
    define ptr addrspace(3) @f() {
      %a = alloca i8, addrspace("A")
      ret ptr addrspace(3) %a
    }
    """
    module = parse(StringIO("".join(headers) + source), resolve_target=resolve)
    assert module is not None
    assert calls == [(b"input-triple", specification.encode())]
    assert module.target_triple == b"resolved-triple"
    assert module.data_layout is resolved
    assert module.globals[0].type == PointerType(2)
    (function,) = module.functions
    assert function.type == PointerType(1)
    assert function.basic_blocks[0].instructions[0].type == PointerType(3)


def test_omitted_headers_remain_omitted_without_resolver() -> None:
    module = parse(StringIO("define void @f() { ret void }"))
    assert module is not None
    assert module.target_triple == b""
    assert module.data_layout.specification == b""
    output = StringIO()
    print_module(print_context(output, module), module)
    assert "target " not in output.getvalue()


@pytest.mark.parametrize("specification", ["p:0:64", "unknown", "e-p:64:64:64:128"])
def test_parser_reports_invalid_layout(
    specification: str, capsys: pytest.CaptureFixture[str]
) -> None:
    module = parse(StringIO(f'target datalayout = "{specification}"\n'))
    assert module is None
    assert "Invalid data layout" in capsys.readouterr().err


def test_target_headers_cannot_change_after_definitions(
    capsys: pytest.CaptureFixture[str],
) -> None:
    assert parse(StringIO('@g = global i8 0\ntarget datalayout = "P1"\n')) is None
    assert "Target definitions must precede" in capsys.readouterr().err


@pytest.mark.parametrize("specification", ["", "p:32:32-i64:64-f80:32-a:64:128"])
def test_sizes_alignments_and_offsets_against_llvm(specification: str) -> None:
    opt = shutil.which("opt")
    if opt is None:
        pytest.skip("requires LLVM opt")
    layout = DataLayout(specification)
    cases: list[tuple[str, Type]] = [
        ("i1", IntegerType(1)),
        ("i24", IntegerType(24)),
        ("i65", IntegerType(65)),
        ("ptr", PointerType(0)),
        ("x86_fp80", typ_x86_fp80),
        ("<3 x i1>", VectorType(IntegerType(1), 3)),
        ("<3 x i32>", VectorType(IntegerType(32), 3)),
        ("[3 x i24]", ArrayType(IntegerType(24), 3)),
        ("{ i8 }", StructType((IntegerType(8),))),
        ("<{ i24, i8 }>", StructType((IntegerType(24), IntegerType(8)), packed=True)),
        (
            "{ i8, i64, i8 }",
            StructType((IntegerType(8), IntegerType(64), IntegerType(8))),
        ),
    ]
    source = [f'target datalayout = "{specification}"']
    expected: list[int] = []
    for spelling, type in cases:
        # A null-base GEP gives the allocation stride; placing the type after
        # an i8 exposes its ABI alignment. LLVM folds both to integer constants.
        expressions = [
            (f"{spelling}, ptr null, i64 1", layout.alloc_size(type)),
            (
                f"{{ i8, {spelling} }}, ptr null, i64 0, i32 1",
                layout.abi_alignment(type),
            ),
        ]
        if isinstance(type, StructType):
            expressions.extend(
                (f"{spelling}, ptr null, i64 0, i32 {index}", offset)
                for index, offset in enumerate(layout.struct_layout(type).field_offsets)
            )
        for expression, value in expressions:
            source.append(
                f"define i64 @query{len(expected)}() {{\n"
                f"ret i64 ptrtoint (ptr getelementptr ({expression}) to i64)\n}}"
            )
            expected.append(value)
    result = subprocess.run(
        [opt, "-passes=instcombine", "-S", "-o", "-"],
        input="\n".join(source),
        text=True,
        capture_output=True,
        check=True,
    )
    assert [
        int(value) for value in re.findall(r"ret i64 (\d+)", result.stdout)
    ] == expected


def test_nested_structs_are_laid_out_once() -> None:
    """Each level holds the one below twice: without remembering layouts this
    takes 2**200 steps."""
    layout = DataLayout()
    type: Type = IntegerType(8)
    for _ in range(200):
        type = StructType((type, type))
    assert layout.alloc_size(type) == 1 << 200
    assert isinstance(type, StructType)
    assert layout.struct_layout(type).field_offsets == (0, 1 << 199)
