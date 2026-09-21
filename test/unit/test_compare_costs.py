from __future__ import annotations

import csv
import shutil
from io import StringIO
from pathlib import Path

import pytest

from compare_costs import Comparison, Cost, compare_file, matched_total, print_report


def test_totals_only_include_matched_functions_and_csv_keeps_failures() -> None:
    rows = [
        Comparison("a.ll", "ok", Cost(2, 10), Cost(3, 14), Cost(4, 15, 1)),
        Comparison("b.ll", "failed", after=Cost(100, 100), errors="unsupported, call"),
    ]
    total = matched_total(rows)
    assert total.llc == Cost(2, 10)
    assert total.after == Cost(4, 15, 1)
    out = StringIO()
    print_report(rows, out, csv_output=True)
    records = list(csv.DictReader(StringIO(out.getvalue())))
    assert records[0]["weighted_delta"] == "5"
    assert records[0]["weighted_delta_percent"] == "50.0"
    assert records[0]["after_capped_blocks"] == "1"
    assert records[1]["llc_weighted"] == ""
    assert records[1]["weighted_delta"] == ""
    assert records[1]["errors"] == "unsupported, call"
    assert records[2]["function"] == "1 matched"


def test_zero_baseline_has_no_percentage() -> None:
    out = StringIO()
    print_report(
        [Comparison("spin.ll", "spin", Cost(0, 0, 1), Cost(0, 0, 1), Cost(0, 0, 1))],
        out,
        csv_output=False,
    )
    assert "0.00/0.00*" in out.getvalue()
    assert "+0.00" in out.getvalue()
    assert "%" not in out.getvalue()


def test_real_pipelines_continue_after_unsupported_project_function(
    tmp_path: Path,
) -> None:
    if shutil.which("llc") is None:
        pytest.skip("requires llc")
    source = tmp_path / "mixed.ll"
    source.write_text(
        "define i32 @unsupported(i32 %x) {\n"
        "  %wide = zext i32 %x to i128\n"
        "  %v = udiv i128 %wide, 3\n"
        "  %narrow = trunc i128 %v to i32\n  ret i32 %narrow\n}\n"
        "define i32 @good(i32 %x) {\n  ret i32 %x\n}\n",
        encoding="utf-8",
    )
    rows = compare_file(source)
    assert [row.function for row in rows] == ["unsupported", "good"]
    assert rows[0].after is None
    assert "project:" in rows[0].errors
    assert rows[1].matched
    assert rows[1].before is not None
    assert rows[1].after is not None
    assert rows[1].after.weighted == 2


def test_direct_calls_have_costs_in_both_pipelines(tmp_path: Path) -> None:
    if shutil.which("llc") is None:
        pytest.skip("requires llc")
    source = tmp_path / "call.ll"
    source.write_text(
        "declare i32 @callee(i32)\n"
        "define i32 @caller(i32 %x) {\n"
        "  %v = call i32 @callee(i32 %x)\n  ret i32 %v\n}\n",
        encoding="utf-8",
    )
    row = compare_file(source)[0]
    assert row.matched
    assert row.errors == ""
