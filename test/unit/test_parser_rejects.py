"""The parser rejects what LLVM 23's parser rejects."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_parse.parser import parse

_TWO_USES = """define void @f(i32 %x) {
  %a = add i32 %x, 1
  %b = add i32 %x, 2
  ret void
  uselistorder i32 %x, INDEXES
}
"""

# A value in metadata is no use: %x has two.
_DEBUG_RECORD = """define void @f(i32 %x) !dbg !3 {
  %a = add i32 %x, 1
    #dbg_value(i32 %x, !1, !DIExpression(), !2)
    #dbg_value(!DIArgList(i32 %x, i32 %a), !1, !DIExpression(), !2)
  %b = add i32 %x, 2
  ret void
  uselistorder i32 %x, INDEXES
}
!1 = !DILocalVariable(name: "x", scope: !3)
!2 = !DILocation(line: 1, scope: !3)
!3 = distinct !DISubprogram(name: "f", unit: !4)
!4 = distinct !DICompileUnit(language: DW_LANG_C11, file: !5)
!5 = !DIFile(filename: "f.c", directory: "/")
"""


def _errors(source: str, capsys: pytest.CaptureFixture[str]) -> list[str]:
    module = parse(StringIO(source))
    errors = capsys.readouterr().err.splitlines()
    assert (module is None) == bool(errors)
    return errors


@pytest.mark.parametrize(
    ("source", "error"),
    [
        (
            "declare void @f(ptr brand_new_attribute)",
            "line 1: Expected ',', got 'brand_new_attribute'",
        ),
        (
            "declare void @f() brand_new_attribute",
            "line 1: Expected global, got 'brand_new_attribute'",
        ),
        (
            "attributes #0 = { brand_new_attribute }",
            "line 1: Expected '}', got 'brand_new_attribute'",
        ),
        (
            "declare void @g()\n"
            "define void @f() {\n"
            "  call void @g() brand_new_attribute\n"
            "  ret void\n"
            "}",
            "line 3: Expected instruction, got 'brand_new_attribute'",
        ),
    ],
)
def test_unknown_attribute_word(
    source: str, error: str, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _errors(source, capsys)[0] == error


def test_attribute_without_keyword(capsys: pytest.CaptureFixture[str]) -> None:
    source = "declare void @f(ptr initializes((0, 4)) dead_on_return) flatten"
    assert _errors(source, capsys) == []


@pytest.mark.parametrize(
    ("indexes", "error"),
    [
        ("{ 2, 0, 1 }", "line 5: Wrong number of indexes, expected 2"),
        ("{ 0 }", "line 5: Expected >= 2 uselistorder indexes"),
        (
            "{ 1, 1 }",
            "line 5: Expected distinct uselistorder indexes in range [0, size)",
        ),
        ("{ 0, 1 }", "line 5: Expected uselistorder indexes to change the order"),
        ("{ }", "line 5: Expected non-empty list of uselistorder indexes"),
    ],
)
def test_use_list_indexes(
    indexes: str, error: str, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _errors(_TWO_USES.replace("INDEXES", indexes), capsys) == [error]


def test_use_list_order_of_debug_record_value(
    capsys: pytest.CaptureFixture[str],
) -> None:
    assert _errors(_DEBUG_RECORD.replace("INDEXES", "{ 1, 0 }"), capsys) == []
    assert _errors(_DEBUG_RECORD.replace("INDEXES", "{ 2, 0, 1 }"), capsys) == [
        "line 7: Wrong number of indexes, expected 2"
    ]


@pytest.mark.parametrize(
    ("body", "error"),
    [
        ("  ret void\n", "line 3: Value has no uses"),
        ("  %a = add i32 %x, 1\n  ret void\n", "line 4: Value only has one use"),
    ],
)
def test_use_list_order_needs_uses(
    body: str, error: str, capsys: pytest.CaptureFixture[str]
) -> None:
    source = f"define void @f(i32 %x) {{\n{body}  uselistorder i32 %x, {{ 1, 0 }}\n}}"
    assert _errors(source, capsys) == [error]


def test_use_list_order_of_forward_block(capsys: pytest.CaptureFixture[str]) -> None:
    """Uses of a block named before it starts count once the body is read."""
    source = """define void @f(i1 %c) {
  br i1 %c, label %next, label %other
other:
  br label %next
next:
  ret void
  uselistorder label %next, { 1, 0 }
}
"""
    assert _errors(source, capsys) == []
    assert _errors(source.replace("{ 1, 0 }", "{ 1, 2, 0 }"), capsys) == [
        "line 7: Wrong number of indexes, expected 2"
    ]


def test_use_list_order_of_phi_block(capsys: pytest.CaptureFixture[str]) -> None:
    """A phi's incoming block is no use of the block."""
    source = """define i32 @f(i1 %c) {
entry:
  br i1 %c, label %a, label %b
a:
  br label %b
b:
  %p = phi i32 [ 1, %entry ], [ 2, %a ]
  ret i32 %p
  uselistorder label %b, { 1, 0 }
}
"""
    assert _errors(source, capsys) == []
    assert _errors(source.replace("label %b, {", "label %a, {"), capsys) == [
        "line 9: Value only has one use"
    ]


def test_use_list_order_ends_the_body(capsys: pytest.CaptureFixture[str]) -> None:
    source = """define void @f(i32 %x) {
  %a = add i32 %x, 1
  %b = add i32 %x, 2
  br label %next
  uselistorder i32 %x, { 1, 0 }
next:
  ret void
}
"""
    assert _errors(source, capsys)[0] == "line 6: Expected '}', got 'next:'"


def test_use_list_order_bb_is_gone(capsys: pytest.CaptureFixture[str]) -> None:
    """LLVM 23 no longer reads `uselistorder_bb`."""
    source = "define void @f() {\n  ret void\n}\nuselistorder_bb @f, %0, { 1, 0 }"
    assert _errors(source, capsys) == ["line 4: Expected global, got 'uselistorder_bb'"]


@pytest.mark.parametrize("source", ["global i32 12", "private constant i32 1"])
def test_global_without_name(source: str, capsys: pytest.CaptureFixture[str]) -> None:
    """LLVM's grammar has a global with nothing in front; its parser does not."""
    word = source.split()[0]
    assert _errors(source, capsys) == [f"line 1: Expected global, got '{word}'"]


@pytest.mark.parametrize(
    "source",
    [
        "!named = !{!0}\n!0 = !{i32 1, distinct !{}}",
        "@g = global i32 0, !foo distinct !{}",
        "declare void @f(metadata)\n"
        "define void @g() {\n"
        "  call void @f(metadata distinct !{})\n"
        "  ret void\n"
        "}",
    ],
)
def test_distinct_operand(source: str, capsys: pytest.CaptureFixture[str]) -> None:
    """Only a metadata definition, `!0 = distinct !{}`, may be distinct."""
    line = source.count("\n", 0, source.index("distinct")) + 1
    assert _errors(source, capsys)[0] == (
        f"line {line}: Expected metadata operand, got 'distinct'"
    )


@pytest.mark.parametrize(
    "element",
    [
        "<vscale x 2 x i32>",
        "[2 x <vscale x 1 x i8>]",
        "{ <vscale x 1 x i8>, <vscale x 1 x i8> }",
    ],
)
def test_scalable_constant_getelementptr(
    element: str, capsys: pytest.CaptureFixture[str]
) -> None:
    """Only the getelementptr instruction takes a scalable element type."""
    source = (
        f"@s = global i64 0\n@g = global ptr getelementptr ({element}, ptr @s, i64 1)"
    )
    assert _errors(source, capsys) == [
        "line 2: Invalid base element for constant getelementptr"
    ]


@pytest.mark.parametrize(
    ("constant", "valid"),
    [
        ("float 0x7FF8000020000000", True),
        ("float 0x7FF4000000000000", True),
        ("float 0x7FF8000000000042", False),
        ("float 0x7FF0000000000001", False),
        ("half 0x7FF8000000000001", False),
    ],
)
def test_nan_payload_must_fit(
    constant: str, valid: bool, capsys: pytest.CaptureFixture[str]
) -> None:
    """A NaN written as a double fits a narrower type only if no payload bit
    is lost, as for LLVM's APFloat."""
    errors = _errors(f"@g = global {constant}", capsys)
    assert errors == (
        [] if valid else ["line 1: Floating-point constant invalid for type"]
    )


@pytest.mark.parametrize(
    "call",
    [
        "i32 @llvm.fabs.f32(i32 1)",
        "float @llvm.fabs.f32(double 1.0)",
        "i8 @llvm.bswap.i32(i8 1)",
    ],
)
def test_invalid_implicit_unary_intrinsic(
    call: str, capsys: pytest.CaptureFixture[str]
) -> None:
    errors = _errors(f"define void @f() {{ call {call} ret void }}", capsys)
    assert len(errors) == 1
    assert "Invalid signature for @llvm." in errors[0]


@pytest.mark.parametrize(
    ("flag", "linkage", "rejected"),
    [
        ("SemanticInterposition", "", True),
        ("SemanticInterposition", "dso_local", False),
        ("SemanticInterposition", "hidden", False),
        ("PIC Level", "", False),
        ("PIC Level", "weak", True),
        ("PIC Level", "linkonce", True),
        ("PIC Level", "weak_odr", False),
    ],
)
def test_interposable_alias_target(
    flag: str, linkage: str, rejected: bool, capsys: pytest.CaptureFixture[str]
) -> None:
    errors = _errors(
        f"""
        @a = global i32 5
        @c = alias i32, ptr @b
        @b = {linkage} alias i32, ptr @a
        !llvm.module.flags = !{{!0}}
        !0 = !{{i32 1, !"{flag}", i32 1}}
    """,
        capsys,
    )
    assert errors == (
        ["Alias cannot point to an interposable alias: @c"] if rejected else []
    )


def test_allocsize_arguments(capsys: pytest.CaptureFixture[str]) -> None:
    assert _errors("define void @f() allocsize(0) { ret void }", capsys) == [
        "@f: 'allocsize' element size argument is out of bounds"
    ]
    assert _errors(
        """
        declare ptr @ok(i32, i64) #0
        declare ptr @short(i32) #0
        declare ptr @pointer(i32, ptr) #0
        attributes #0 = { allocsize(0, 1) }
    """,
        capsys,
    ) == [
        "@short: 'allocsize' number of elements argument is out of bounds",
        "@pointer: 'allocsize' number of elements argument must refer to an "
        "integer parameter",
    ]


def test_allocsize_call_arguments(capsys: pytest.CaptureFixture[str]) -> None:
    """At a call site the index names a parameter of the called function
    type, directly or through a group, as llvm-as checks it."""
    assert _errors(
        """
        declare ptr @f(i64, ptr)
        define void @g(i64 %n, ptr %q) {
          %ok = call ptr @f(i64 %n, ptr %q) allocsize(0)
          %far = call ptr @f(i64 %n, ptr %q) allocsize(2)
          %pointer = call ptr @f(i64 %n, ptr %q) #0
          ret void
        }
        attributes #0 = { allocsize(0, 1) }
    """,
        capsys,
    ) == [
        "call in @g: 'allocsize' element size argument is out of bounds",
        "call in @g: 'allocsize' number of elements argument must refer to "
        "an integer parameter",
    ]
