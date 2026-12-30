"""Parse and print a mixed AArch64 MIR file without the pass driver."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from aarch64.dialect import AARCH64_DIALECT
from aarch64.parse import parse_mir
from aarch64.print import print_context
from ir.print import DIALECT_ALIASES
from mir.mioperation import (
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_file
from x86.dialect import X86_DIALECT

SOURCE = Path(__file__).parents[1] / "aarch64" / "registers.mi"


def test_diagnostic_aliases() -> None:
    for dialect in (X86_DIALECT, AARCH64_DIALECT):
        assert DIALECT_ALIASES[dialect.name] == dialect.alias


def test_register_roundtrip() -> None:
    expected = SOURCE.read_text(encoding="utf-8")
    text = expected.replace("a = import aarch64", "arm = import aarch64").replace(
        "a.", "arm."
    )
    module = parse_mir(StringIO(text))
    for function in module.functions:
        ctx = MIVerifyContext(dialect=AARCH64_DIALECT, final_register_classes=True)
        check_function(ctx, function)
        assert not ctx.errors
    movk = module.functions[1].entry().operations[1]
    src = operand_constraints(movk)[0]
    dst = movk.results[0].type
    assert isinstance(src, RegisterClassOperand) and src.tied_to == 0
    assert isinstance(dst, RegisterClassResult) and dst.tied_to == 0
    out = StringIO()
    print_file(print_context(out), module)
    assert out.getvalue() == expected


@pytest.mark.parametrize(
    ("before", "after", "error"),
    [
        ("[42, 16]", "[42, 8]", "MOVKXi: invalid shift 8"),
        ("[60]", "[63]", "ORRXri: invalid imm 63"),
        ("[2]", "[192]", "ADDXrs: invalid shift 192"),
        ("[a.w0]", "[a.sp]", "not in class"),
        ("<sub_32>", "<sub_8>", "unknown subregister"),
        ("a.gpr64sp", "a.unknown", "unknown AArch64 register or class"),
        ("a.RET", "a.UNKNOWN", "unknown aarch64 operation"),
    ],
)
def test_bad_operand(before: str, after: str, error: str) -> None:
    text = SOURCE.read_text(encoding="utf-8").replace(before, after)
    with pytest.raises(ParseError, match=error):
        parse_mir(StringIO(text))


@pytest.mark.parametrize("pad", ["abnormal_entry", "landing_pad(cleanup)"])
@pytest.mark.parametrize("direct", [False, True])
@pytest.mark.parametrize("weighted", [False, True])
def test_invoke_probabilities(pad: str, direct: bool, weighted: bool) -> None:
    """A direct invoke shares one set of brackets with its symbol."""
    fields = ["private @callee"] if direct else []
    if weighted:
        fields.append("probabilities=(0x7fffffff, 0x00000001), profiled=true")
    bracket = f" [{', '.join(fields)}]" if fields else ""
    opcode = "BL_INVOKE" if direct else "BLR_INVOKE"
    target = "" if direct else ", %p:a.gpr64"
    text = f"""target triple = "aarch64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n32:64-S128"
a = import aarch64
func @caller {{
  ^entry(%s:state, %p:a.x0):
    %t:state, %lr:a.lr = a.{opcode}{bracket} %s:state{target}
    > ^ok %t
    > ^unwind %t
  ^ok(%normal:state):
    a.RET %lr:a.lr
    > ^exit %normal
  ^unwind(%failure:state) {pad}:
    %end:state = a.UNREACHABLE %failure:state
  ^exit(%result:state):
}}
"""
    module = parse_mir(StringIO(text))
    out = StringIO()
    print_file(print_context(out), module)
    assert out.getvalue() == text
