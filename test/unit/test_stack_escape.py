"""Stack address escape facts survive MIR text without weakening old inputs."""

from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Block
from mir.mioperation import RegisterClassResult
from mir.mistack import StackObject
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.gen.registers import CLS_GR64, CLS_VR128
from x86.mutate import make_spill_slot
from x86.print import print_context


@pytest.mark.parametrize(
    "attribute,expected",
    [("", False), (", does_not_escape=true", True), (", does_not_escape=false", False)],
)
def test_escape_fact_roundtrip(attribute: str, expected: bool) -> None:
    source = (
        "func @f {\n  ^entry:\n  frame {\n"
        f"    stack.0: size=8, align=8{attribute}\n  }}\n}}\n"
    )
    (function,) = parse_mir_fragment(StringIO(source))
    assert function.stack_objects[0].does_not_escape is expected
    output = StringIO()
    print_function(print_context(output), function)
    (again,) = parse_mir_fragment(StringIO(output.getvalue()))
    assert again.stack_objects[0].does_not_escape is expected
    assert ("does_not_escape=true" in output.getvalue()) is expected


def test_invalid_escape_fact_is_rejected() -> None:
    with pytest.raises(ParseError, match=r"true.*false"):
        parse_mir_fragment(
            StringIO(
                "func @f {\n  frame {\n"
                "    stack.0: size=8, align=8, does_not_escape=perhaps\n  }\n}\n"
            )
        )


def test_default_and_compiler_private_slots() -> None:
    assert not StackObject(8, 8).does_not_escape
    for register_class, size in ((CLS_GR64, 8), (CLS_VR128, 16)):
        slot = make_spill_slot(
            Block().add_argument(RegisterClassResult(register_class))
        )
        assert slot.does_not_escape
        assert slot.size_bytes == size
        assert slot.alignment == size
