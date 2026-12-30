"""A target's own spelling in the shared emission of global data."""

from __future__ import annotations

from io import StringIO

import pytest

from asm_emit.data import emit_globals
from asm_emit.format import (
    ELF,
    GENERIC_SYNTAX,
    MACHO,
    AssemblyFormat,
    TargetSyntax,
    begin_function,
    global_symbol_names,
)
from asm_emit.macho import macho_section
from llvm_ir.linkage import Linkage
from llvm_parse.parser import parse
from passes.refusal import RefusedInputError

_SOURCE = """
    target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128"
    @half = global i16 3
    @word = global i32 5
    @pointer = global ptr @word
    @str = private unnamed_addr constant [4 x i8] c"abc\\00"
    @to_str = global ptr @str
"""

# As llc spells them for AArch64.
_ELF_SYNTAX = TargetSyntax({1: ".byte", 2: ".hword", 4: ".word", 8: ".xword"})
_MACHO_SYNTAX = TargetSyntax(GENERIC_SYNTAX.data_directives, private_global_prefix="l")


def _globals(format: AssemblyFormat) -> str:
    module = parse(StringIO(_SOURCE))
    assert module is not None
    output = StringIO()
    emit_globals(
        output,
        module.globals,
        format=format,
        data_layout=module.data_layout,
        footer=False,
    )
    return output.getvalue()


def test_generic_syntax() -> None:
    text = _globals(ELF)
    assert "\t.short\t3\n" in text
    assert "\t.quad\tword\n" in text
    assert "\t.quad\t.Lstr\n" in text


def test_target_data_directives() -> None:
    text = _globals(ELF.with_syntax(_ELF_SYNTAX))
    assert "\t.hword\t3\n" in text
    assert "\t.word\t5\n" in text
    assert "\t.xword\tword\n" in text
    assert ".quad" not in text and ".short" not in text


def test_private_global_prefix() -> None:
    format = MACHO.with_syntax(_MACHO_SYNTAX)
    text = _globals(format)
    assert "\nlstr:\n" in text
    assert "\t.quad\tlstr\n" in text
    # Temporary labels keep the format's prefix.
    assert format.private_label("func_end0") == "Lfunc_end0"
    module = parse(StringIO(_SOURCE))
    assert module is not None
    assert global_symbol_names(module.globals, format)["str"] == "lstr"


def test_code_fill() -> None:
    plain = StringIO()
    begin_function(plain, "f", Linkage.EXTERNAL, 4, ELF)
    assert ".p2align\t2\n" in plain.getvalue()
    filled = StringIO()
    syntax = TargetSyntax(GENERIC_SYNTAX.data_directives, code_fill="0x90")
    begin_function(filled, "f", Linkage.EXTERNAL, 16, ELF.with_syntax(syntax))
    assert ".p2align\t4, 0x90\n" in filled.getvalue()


def test_macho_section_specifier() -> None:
    assert macho_section(b"__DATA, __item, regular") == ".section\t__DATA,__item"
    assert macho_section(b"__TEXT,__stubs,symbol_stubs,none,0xc") == (
        ".section\t__TEXT,__stubs,symbol_stubs,none,12"
    )
    assert macho_section(b"__TEXT,__fn,regular,no_dead_strip + pure_instructions") == (
        ".section\t__TEXT,__fn,regular,pure_instructions+no_dead_strip"
    )


@pytest.mark.parametrize(
    "spec",
    [
        b"__TEXT",
        b"__TEXT, ",
        b"__TEXT,12345678901234567",
        b"__TEXT,__s,invalid",
        b"__TEXT,__s,regular,invalid",
        b"__TEXT,__s,symbol_stubs",
        b"__TEXT,__s,symbol_stubs,none,bad",
        b"__TEXT,__s,regular,none,8",
    ],
)
def test_invalid_macho_section(spec: bytes) -> None:
    with pytest.raises(RefusedInputError, match="Mach-O"):
        macho_section(spec)
