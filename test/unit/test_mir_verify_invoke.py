# ruff: noqa: E501  (MIR text keeps its lines whole)
"""The verifier's rules for invokes and landing pads, on the MIR instruction
selection makes of a call that may throw, and on broken variants of it."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment

CLOBBERS = (
    "0x1e7ffff0c0000000200000000fc8010ff0000067ffffffffffffe001f80002f9000080003c0000c3"
)

MIR = f"""
func @f {{
  entry(%v:state, %v.0:$RDI, %v.1:$RSP, %v.2:$RBX, %v.3:$RBP, %v.4:$R12, %v.5:$R13, %v.6:$R14, %v.7:$R15) {{
    %v.9:state = FrameSetup %v:state
    %v.10:GR64 = ARBITRARY GR64
    %v.12:state, %v.13:$RAX = CALL64pcrel32_INVOKE @may_throw@PLT, {CLOBBERS} | %v:state, %v.0:$RDI, %v.9:state
  > done %v.12, %v.13
  > lpad.pad %v.12, %v.10, %v.10
  }}
  done(%v.14:state, %v.15:$RAX) {{
    RET64
  > exit %v.14, %v.15, %v.1, %v.2, %v.3, %v.4, %v.5, %v.6, %v.7
  }}
  lpad(%v.16:state, %v.17:GR64, %v.18:GR64) {{
    %v.19:state = CALL64pcrel32 @_Unwind_Resume@PLT, {CLOBBERS} | %v.16:state, %v.17:$RDI, %v.9:state
    %v.20:state = TRAP %v.19:state
  }}
  lpad.pad(%v.21:state, %v.22:$RAX, %v.23:$RDX) landing_pad {{
    JMP_1
  > lpad %v.21, %v.22, %v.23
  }}
  exit(%v.24:state, %v.25:$RAX, %v.26:$RSP, %v.27:$RBX, %v.28:$RBP, %v.29:$R12, %v.30:$R13, %v.31:$R14, %v.32:$R15) {{
  }}
}}
"""


def _errors(text: str) -> list[str]:
    (function,) = parse_mir_fragment(StringIO(text))
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return ctx.errors


def test_selected_invoke_verifies() -> None:
    assert _errors(MIR) == []


@pytest.mark.parametrize(
    "old, new, message",
    [
        # The unwinder sets the landing pad's registers; nothing else may.
        (
            "> lpad.pad %v.12, %v.10, %v.10",
            "> lpad.pad %v.12, %v.0, %v.10",
            "arguments, and only those, are set by the unwinder",
        ),
        # The call's result exists only when it returns.
        (
            "> lpad %v.21, %v.22, %v.23",
            "> lpad %v.21, %v.13, %v.23",
            "An invoke's results exist only on its normal edge",
        ),
        # Without the property the unwind edge leads nowhere the unwinder
        # can land.
        (
            "lpad.pad(%v.21:state, %v.22:$RAX, %v.23:$RDX) landing_pad {",
            "lpad.pad(%v.21:state, %v.22:$RAX, %v.23:$RDX) {",
            "INVOKE needs a normal successor, then a landing pad",
        ),
    ],
)
def test_broken_invoke(old: str, new: str, message: str) -> None:
    assert old in MIR
    errors = _errors(MIR.replace(old, new))
    assert any(message in error for error in errors), errors
