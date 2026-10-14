"""The target callback distinguishes CPU, condition and encoding restrictions."""

from __future__ import annotations

from io import StringIO

import pytest

from test.mir.fixtures import parse_mir_fragment
from x86.gen.features import X86Feature
from x86.macro_fusion import X86MacroFusion


@pytest.mark.parametrize(
    ("operation", "condition", "expected"),
    [
        ("%f:x.eflags = x.CMP64rr %a:x.gr64, %b:x.gr64", "equal", True),
        ("%f:x.eflags = x.CMP64rr %a:x.gr64, %b:x.gr64", "parity", False),
        ("%f:x.eflags = x.TEST64rr %a:x.gr64, %a:x.gr64", "parity", True),
        ("%v:x.gr64, %f:x.eflags = x.AND64ri32 [7] %a:x.gr64", "overflow", True),
        ("%v:x.gr64, %f:x.eflags = x.ADD64ri32 [7] %a:x.gr64", "below", True),
        ("%v:x.gr64, %f:x.eflags = x.ADD64ri32 [7] %a:x.gr64", "sign", False),
        ("%v:x.gr64, %f:x.eflags = x.INC64r %a:x.gr64", "not_equal", True),
        ("%v:x.gr64, %f:x.eflags = x.INC64r %a:x.gr64", "below", False),
        ("%v:x.gr64, %f:x.eflags = x.XOR64rr %a:x.gr64, %b:x.gr64", "equal", False),
        (
            "%st:state, %f:x.eflags = x.CMP64mr [8(#2)] %s:state, %b:x.gr64, %a:x.gr64",
            "not_equal",
            True,
        ),
        (
            "%st:state, %f:x.eflags = x.CMP64mi32 [(#1), 7] %s:state, %a:x.gr64",
            "equal",
            False,
        ),
        (
            "%st:state, %f:x.eflags = x.CMP64mr [@g@RIPREL] %s:state, %b:x.gr64",
            "equal",
            False,
        ),
    ],
)
def test_pair_rules(operation: str, condition: str, expected: bool) -> None:
    (function,) = parse_mir_fragment(
        StringIO(f"""func @f {{
      ^entry(%s:state, %a:x.rdi, %b:x.rsi):
        {operation}
        x.JCC_1 [$x.{condition}] %f:x.eflags
        > ^yes %s
        > ^no %s
      ^yes(%ys:state):
        x.RET64
        > ^exit %ys
      ^no(%ns:state):
        x.RET64
        > ^exit %ns
      ^exit(%es:state):
    }}""")
    )
    first, second = function.entry().operations
    assert (
        X86MacroFusion(X86Feature.TuningMacroFusion).should_schedule_adjacent(
            first, second
        )
        is expected
    )
    assert not X86MacroFusion(X86Feature(0)).should_schedule_adjacent(first, second)
    branch_fusion = X86MacroFusion(X86Feature.TuningBranchFusion)
    if operation.startswith("%f:x.eflags = x.CMP"):
        assert branch_fusion.should_schedule_adjacent(first, second)
    elif operation.startswith("%v:"):
        assert not branch_fusion.should_schedule_adjacent(first, second)
