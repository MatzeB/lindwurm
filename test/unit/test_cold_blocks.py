"""Which counts a profile summary calls hot and cold, and the blocks of a
function that follow from them."""

from __future__ import annotations

from io import StringIO

import pytest

from isel.llvm2mir import llvm2mir
from llvm_analysis.profile_summary import ProfileThresholds, profile_thresholds
from llvm_ir.module import Module
from llvm_parse.parser import parse
from mir.cold_blocks import cold_blocks
from mir.mifunction import COLD, MIFunction, ProfileCounts, get_value_name


def _summary(
    hot: int, cold: int, kind: str = "InstrProf", total: int | None = None
) -> str:
    total_count = "" if total is None else ", !8"
    return f"""
!llvm.module.flags = !{{!1}}
!1 = !{{i32 1, !"ProfileSummary", !2}}
!2 = !{{!3{total_count}, !4}}
!3 = !{{!"ProfileFormat", !"{kind}"}}
!4 = !{{!"DetailedSummary", !5}}
!5 = !{{!6, !7}}
!6 = !{{i32 990000, i64 {hot}, i32 4}}
!7 = !{{i32 999999, i64 {cold}, i32 9}}
!8 = !{{!"TotalCount", i64 {total or 0}}}
"""


def _parse(text: str) -> Module:
    module = parse(StringIO(text))
    assert module is not None
    return module


@pytest.mark.parametrize(
    ("hot", "cold", "total", "expected"),
    [
        (1000, 2, None, (1000, 2, 2)),
        # No count is both hot and cold.
        (7, 7, None, (7, 6, 6)),
        (0, 0, None, (1, 0, 0)),
        # Cold code ran at most a millionth of all executions.
        (1000, 2, 2_000_000, (1000, 2, 2)),
        (1000, 2, 1_999_999, (1000, 2, 1)),
        (1000, 2, 999_999, (1000, 2, 0)),
        (333333333, 333333333, 4333333340, (333333333, 333333332, 4333)),
    ],
)
def test_thresholds(
    hot: int, cold: int, total: int | None, expected: tuple[int, int, int]
) -> None:
    thresholds = profile_thresholds(_parse(_summary(hot, cold, total=total)))
    assert thresholds == ProfileThresholds(*expected, sample=False)


def test_no_summary_no_thresholds() -> None:
    assert profile_thresholds(_parse("define void @f() { ret void }")) is None


_FUNCTION = """
declare void @g()
define void @f(i1 %c) !prof !10 {
entry:
  br i1 %c, label %rare, label %usual, !prof !11
rare:
  call void @g()CALLS
  br label %usual
usual:
  ret void
}
"""


def _transferred(count: int, kind: str = "InstrProf", calls: int = 0) -> MIFunction:
    attachment = ", !prof !12" if calls else ""
    module = _parse(
        _FUNCTION.replace("CALLS", attachment)
        + f'!10 = !{{!"function_entry_count", i64 {count}}}\n'
        + '!11 = !{!"branch_weights", i32 1, i32 99}\n'
        + (f'!12 = !{{!"branch_weights", i32 {calls}}}\n' if calls else "")
        + _summary(1000, 2, kind)
    )
    return llvm2mir(module.functions[-1])


@pytest.mark.parametrize(
    ("count", "cold"),
    [
        # 1% of 249 is 2.49, which rounds to the cold count; of 251 to 3.
        (249, {"rare"}),
        (251, set()),
        (0, {"entry", "rare", "usual"}),
        (2, {"entry", "rare", "usual"}),
    ],
)
def test_cold_blocks(count: int, cold: set[str]) -> None:
    function = _transferred(count)
    assert function.profile_counts == ProfileCounts(count, 2)
    blocks = cold_blocks(function) - {function.exit()}
    assert {get_value_name(block) for block in blocks} == cold
    assert function.has_property(COLD) is (len(cold) == 3)


def test_sampled_calls_contradict_a_cold_entry() -> None:
    assert _transferred(0, "SampleProfile").has_property(COLD)
    function = _transferred(0, "SampleProfile", calls=500)
    assert function.profile_counts is None
    assert not cold_blocks(function)


def test_no_summary_no_cold_blocks() -> None:
    module = _parse(
        "define void @f() !prof !0 { ret void }\n"
        '!0 = !{!"function_entry_count", i64 0}\n'
    )
    function = llvm2mir(module.functions[0])
    assert function.profile_counts is None
    assert not function.has_property(COLD)
    assert not cold_blocks(function)
