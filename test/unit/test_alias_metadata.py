"""LLVM's alias metadata read into self-contained facts, and its rules."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ops import LLVMValueType, LoadProperties
from llvm_ir.alias_metadata import (
    AliasFactPool,
    AliasFacts,
    TBAATag,
    alias_scopes,
    merged_alias_facts,
    scopes_disjoint,
    tbaa_disjoint,
    tbaa_tag,
)
from llvm_ir.metadata_kinds import MD_ALIAS_SCOPE, MD_NOALIAS, MD_TBAA
from llvm_parse.parser import parse
from mir_print.print import print_file
from test.mir.fixtures import transfer_to_mir
from x86.parse import parse_mir
from x86.print import print_context

# struct S { int a; int b; float c; struct T { int x; short y; } t; };
# as clang writes it, plus a second type tree under another root.
SOURCE = """
define void @f(ptr %p) {
  load i32, ptr %p, !tbaa !10
  load i32, ptr %p, !tbaa !11
  load float, ptr %p, !tbaa !12
  load i32, ptr %p, !tbaa !13
  load i16, ptr %p, !tbaa !14
  load i32, ptr %p, !tbaa !15
  load float, ptr %p, !tbaa !16
  load i8, ptr %p, !tbaa !17
  load ptr, ptr %p, !tbaa !18
  load i32, ptr %p, !tbaa !19
  load i32, ptr %p, !tbaa !20
  load i32, ptr %p, !tbaa !21
  load i32, ptr %p, !tbaa !22
  load i32, ptr %p, !alias.scope !30, !noalias !31
  load i32, ptr %p, !alias.scope !31, !noalias !30
  load i32, ptr %p, !alias.scope !30
  ret void
}
!0 = !{!"Simple C/C++ TBAA"}
!1 = !{!"omnipotent char", !0, i64 0}
!2 = !{!"int", !1, i64 0}
!3 = !{!"float", !1, i64 0}
!4 = !{!"short", !1, i64 0}
!5 = !{!"any pointer", !1, i64 0}
!6 = !{!"T", !2, i64 0, !4, i64 4}
!7 = !{!"S", !2, i64 0, !2, i64 4, !3, i64 8, !6, i64 12}
!8 = !{!"Other TBAA"}
!9 = !{!"int", !8, i64 0}
!10 = !{!7, !2, i64 0}
!11 = !{!7, !2, i64 4}
!12 = !{!7, !3, i64 8}
!13 = !{!7, !2, i64 12}
!14 = !{!7, !4, i64 16}
!15 = !{!2, !2, i64 0}
!16 = !{!3, !3, i64 0}
!17 = !{!1, !1, i64 0}
!18 = !{!5, !5, i64 0}
!19 = !{!6, !2, i64 0}
!20 = !{!9, !9, i64 0}
!21 = !{!7, !2}
!22 = !{!7, !7, i64 0}
!30 = !{!32}
!31 = !{!33}
!32 = distinct !{!32, !34, !"f: argument 0"}
!33 = distinct !{!33, !34, !"f: argument 1"}
!34 = distinct !{!34, !"f"}
"""


@pytest.fixture(scope="module")
def tags() -> dict[str, TBAATag | None]:
    module = parse(StringIO(SOURCE))
    assert module is not None
    loads = module.functions[0].basic_blocks[0].instructions
    names = [
        "s.a",
        "s.b",
        "s.c",
        "s.t.x",
        "s.t.y",
        "int",
        "float",
        "char",
        "pointer",
        "t.x",
        "other_int",
        "bad",
        "s",
    ]
    return {
        name: tbaa_tag(dict(load.metadata)[MD_TBAA])
        for name, load in zip(names, loads, strict=False)
    }


def test_tags_read_paths(tags: dict[str, TBAATag | None]) -> None:
    s_a = tags["s.a"]
    assert s_a == TBAATag(
        access=2, chain=(2, 1, 0), path=((7, 0), (2, 0), (1, 0), (0, 0))
    )
    s_t_y = tags["s.t.y"]
    assert s_t_y is not None
    assert s_t_y.path == ((7, 16), (6, 4), (4, 0), (1, 0), (0, 0))
    assert tags["bad"] is None
    # An access of a whole struct is no fact.
    assert tags["s"] is None


@pytest.mark.parametrize(
    "first,second,disjoint",
    [
        # Different fields of one struct.
        ("s.a", "s.b", True),
        ("s.a", "s.c", True),
        ("s.b", "s.t.x", True),
        # A field and a plain access of its type may be the same object.
        ("s.a", "int", False),
        ("s.t.x", "int", False),
        ("s.t.x", "t.x", False),
        ("s.t.y", "t.x", True),
        # Different scalar types.
        ("int", "float", True),
        ("s.c", "int", True),
        ("int", "pointer", True),
        # char is every type's ancestor.
        ("char", "int", False),
        ("char", "s.c", False),
        # Another type tree tells nothing.
        ("int", "other_int", False),
        ("int", "int", False),
    ],
)
def test_tbaa_rules(
    tags: dict[str, TBAATag | None], first: str, second: str, disjoint: bool
) -> None:
    a, b = tags[first], tags[second]
    assert a is not None and b is not None
    assert tbaa_disjoint(a, b) is disjoint
    assert tbaa_disjoint(b, a) is disjoint


def test_scopes() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    loads = module.functions[0].basic_blocks[0].instructions[13:16]
    facts = []
    for load in loads:
        metadata = dict(load.metadata)
        scopes = alias_scopes(metadata[MD_ALIAS_SCOPE])
        noalias = alias_scopes(metadata[MD_NOALIAS]) if MD_NOALIAS in metadata else None
        facts.append((scopes, noalias))
    (s0, n0), (s1, n1), (s2, n2) = facts
    assert s0 == ((32, 34),) and n0 == ((33, 34),)
    # Each is in a scope the other excludes.
    assert scopes_disjoint(s0, n0, s1, n1)
    # The same scope, and no exclusion of it.
    assert not scopes_disjoint(s0, n0, s2, n2)
    # One side excluding the other's scope is enough.
    assert scopes_disjoint(s2, n2, s1, n1)
    assert not scopes_disjoint(None, None, s1, n1)


def test_merged_facts(tags: dict[str, TBAATag | None]) -> None:
    a = AliasFacts(tags["int"], ((1, 9), (2, 9), (5, 7)), ((3, 9), (4, 9)))
    b = AliasFacts(tags["int"], ((2, 9), (6, 9)), ((4, 9),))
    pool = AliasFactPool()
    merged = merged_alias_facts([a, b], pool)
    repeated = merged_alias_facts([b, a], pool)
    assert repeated.tbaa is merged.tbaa
    assert repeated.alias_scopes is merged.alias_scopes
    assert repeated.noalias_scopes is merged.noalias_scopes
    assert merged.tbaa == tags["int"]
    # The domains both have scopes in, all their scopes there.
    assert merged.alias_scopes == ((1, 9), (2, 9), (6, 9))
    assert merged.noalias_scopes == ((4, 9),)
    c = AliasFacts(tags["float"])
    assert merged_alias_facts([a, c], pool) == AliasFacts()


def test_copies_leave_the_facts_out() -> None:
    """A load made from another through `source=` does not inherit facts
    about the other's bytes; legalizing the same access keeps them."""
    module = parse(StringIO(SOURCE))
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    original = load.props(ops.MemoryAccessProperties)
    assert original.tbaa is not None
    copy = build(
        load.block,
        ops.I_Load,
        (load.operands[0].value,),
        LoadProperties(),
    )
    copy.add_result(LLVMValueType(g.value_type(load.results[0])))
    props = copy.props(ops.MemoryAccessProperties)
    assert props.tbaa is None and props.alias_scopes is None
    assert props.align == original.align
    kept = build(
        load.block,
        ops.I_Load,
        (load.operands[0].value,),
        LoadProperties(tbaa=original.tbaa),
    )
    kept.add_result(LLVMValueType(g.value_type(load.results[0])))
    assert kept.props(ops.MemoryAccessProperties).tbaa == original.tbaa


def test_module_uniques_facts_during_transfer_and_mir_parse() -> None:
    source = """
    define i32 @f(ptr %p) {
      %x = load i32, ptr %p, !tbaa !3, !alias.scope !6
      ret i32 %x
    }
    define i32 @g(ptr %p) {
      %x = load i32, ptr %p, !tbaa !4, !noalias !7
      ret i32 %x
    }
    !0 = !{!"root"}
    !1 = !{!"char", !0, i64 0}
    !2 = !{!"int", !1, i64 0}
    !3 = !{!2, !2, i64 0}
    !4 = !{!2, !2, i64 0}
    !5 = distinct !{!5}
    !6 = !{!8}
    !7 = !{!8}
    !8 = distinct !{!8, !5}
    """
    llvm = parse(StringIO(source))
    assert llvm is not None
    first = transfer_to_mir(llvm.functions[0])
    mir = first.module
    assert mir is not None
    transfer_to_mir(llvm.functions[1], module=mir)
    printed = StringIO()
    print_file(print_context(printed), mir)
    text = printed.getvalue()
    parsed = parse_mir(StringIO(text))
    other = parse_mir(StringIO(text))
    roundtrip = StringIO()
    print_file(print_context(roundtrip), parsed)
    assert roundtrip.getvalue() == text
    tags = []
    for module in (mir, parsed, other):
        a, b = [
            next(op.props(LoadProperties) for op in fn.entry() if op.name is ops.I_Load)
            for fn in module.functions
        ]
        assert a.tbaa is not None and a.tbaa is b.tbaa
        assert a.alias_scopes is not None and a.alias_scopes is b.noalias_scopes
        tags.append(a.tbaa)
    assert tags[0] == tags[1] == tags[2]
    assert tags[0] is not tags[1] and tags[1] is not tags[2]
