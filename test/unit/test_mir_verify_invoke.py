# ruff: noqa: E501  (MIR text keeps its lines whole)
"""The verifier's rules for invokes and landing pads, on the MIR instruction
selection makes of a call that may throw, and on broken variants of it."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment

CLOBBERS = (
    "0x1e7ffff0c0000000200000000ffffffff0000067ffffffffffffe001f80002f9000080003c0000c3"
)

MIR = f"""
func @f {{
  ^entry(%v:state, %v.0:x.rdi, %v.1:x.rsp, %v.2:x.rbx, %v.3:x.rbp, %v.4:x.r12, %v.5:x.r13, %v.6:x.r14, %v.7:x.r15):
    %v.9:state = g.frame_setup %v:state
    %v.10.u2:x.gr64 = g.arbitrary [x.gr64]
    %v.10.u1:x.gr64 = g.arbitrary [x.gr64]
    %v.12:state, %v.13:x.rax = x.CALL64pcrel32_INVOKE [@may_throw@PLT, {CLOBBERS}] %v:state, %v.0:x.rdi, %v.9:state
    > ^done %v.12, %v.13
    > ^lpad.pad %v.12, %v.10.u1, %v.10.u2
  ^done(%v.14:state, %v.15:x.rax):
    x.RET64
    > ^exit %v.14, %v.15, %v.1, %v.2, %v.3, %v.4, %v.5, %v.6, %v.7
  ^lpad(%v.16:state, %v.17:x.gr64, %v.18:x.gr64):
    %v.19:state = x.CALL64pcrel32 [@_Unwind_Resume@PLT, {CLOBBERS}] %v.16:state, %v.17:x.rdi, %v.9:state
    %v.20:state = x.TRAP %v.19:state
  ^lpad.pad(%v.21:state, %v.22:x.rax, %v.23:x.rdx) landing_pad:
    x.JMP_1
    > ^lpad %v.21, %v.22, %v.23
  ^exit(%v.24:state, %v.25:x.rax, %v.26:x.rsp, %v.27:x.rbx, %v.28:x.rbp, %v.29:x.r12, %v.30:x.r13, %v.31:x.r14, %v.32:x.r15):
}}
"""


def _errors(text: str) -> list[str]:
    (function,) = parse_mir_fragment(StringIO(text))
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return ctx.errors


def test_selected_invoke_verifies() -> None:
    assert _errors(MIR) == []


def test_invoke_result_on_second_edge_of_later_branch() -> None:
    original = """  ^done(%v.14:state, %v.15:x.rax):
    x.RET64
    > ^exit %v.14, %v.15, %v.1, %v.2, %v.3, %v.4, %v.5, %v.6, %v.7
"""
    successors = """  ^done(%v.14:state, %v.15:x.rax):
    %flags:x.eflags = x.TEST64rr %v.15:x.gr64, %v.15:x.gr64
    x.JCC_1 [$x.not_equal] %flags:x.eflags
    > ^ret %v.14, %v.15
    > ^zero %v.14, %v.13
  ^ret(%ret.state:state, %ret.value:x.rax):
    x.RET64
    > ^exit %ret.state, %ret.value, %v.1, %v.2, %v.3, %v.4, %v.5, %v.6, %v.7
  ^zero(%zero.state:state, %zero.value:x.rax):
    x.RET64
    > ^exit %zero.state, %zero.value, %v.1, %v.2, %v.3, %v.4, %v.5, %v.6, %v.7
"""
    assert original in MIR
    assert _errors(MIR.replace(original, successors)) == []


@pytest.mark.parametrize(
    "old, new, message",
    [
        # The unwinder sets the landing pad's registers; nothing else may.
        (
            "> ^lpad.pad %v.12, %v.10.u1, %v.10.u2",
            "> ^lpad.pad %v.12, %v.0, %v.10.u2",
            "arguments, and only those, are set by the unwinder",
        ),
        # The call's result exists only when it returns.
        (
            "> ^lpad %v.21, %v.22, %v.23",
            "> ^lpad %v.21, %v.13, %v.23",
            "An invoke's results exist only on its normal edge",
        ),
        # Without the property the unwind edge leads nowhere the unwinder
        # can land.
        (
            "^lpad.pad(%v.21:state, %v.22:x.rax, %v.23:x.rdx) landing_pad:",
            "^lpad.pad(%v.21:state, %v.22:x.rax, %v.23:x.rdx):",
            "INVOKE needs a normal successor, then a landing pad",
        ),
    ],
)
def test_broken_invoke(old: str, new: str, message: str) -> None:
    assert old in MIR
    errors = _errors(MIR.replace(old, new))
    assert any(message in error for error in errors), errors
