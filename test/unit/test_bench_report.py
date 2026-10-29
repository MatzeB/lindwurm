"""bench.py's --html page from saved --json results (--from-json)."""

from __future__ import annotations

import json
import math
import subprocess
import sys
from pathlib import Path
from typing import Any

import pytest

from test.unit.test_bench import ROOT, bench

INPUTS = Path(__file__).parent / "inputs"
DYNAMORIO = INPUTS / "bench_report_dynamorio.json"
PERF = INPUTS / "bench_report_perf.json"


def bundles(page: str) -> list[dict[str, Any]]:
    """The Pivoette bundles of a page, in order."""
    start = '<script type="application/json">'
    return [
        json.loads(part.partition("</script>")[0].replace("<\\/", "</"))
        for part in page.split(start)[1:]
    ]


def test_saved_results_merge() -> None:
    saved = bench.load_saved_results([DYNAMORIO, PERF])
    by = {(r.benchmark, r.config): r for r in saved.results}
    assert [c.label for c in saved.configs] == ["llpc", "llc"]
    mandel = by["Misc/mandel", "llpc"]
    # The DynamoRIO run's Ir and code sizes, the perf run's events.
    assert mandel.counters == {
        "Ir": 2000.0,
        "cycles": 4000.0,
        "instructions": 2100.0,
        "branch-misses": 10.0,
    }
    assert mandel.spread == {"cycles": (3900.0, 4100.0)}
    assert mandel.code_size["main"].executed_bytes == 8000
    assert mandel.profiles == []
    assert mandel.disturbed == 0.25
    assert by["MultiSource/Benchmarks/Olden/bh", "llpc"].status == "BUILD"
    # Named in the recorded command and in the newer field; the unnamed one
    # is named after a build directory the command does not show.
    assert saved.external == {"spec", "zstd"}
    assert bench.saved_events(saved.results) == (
        "cycles",
        "instructions",
        "branch-misses",
        "Ir",
    )


def test_merge_keeps_the_first_failure() -> None:
    failed = bench.Result("a", "llpc", status="WRONG", detail="fpcmp")
    bench.merge_result(failed, bench.Result("a", "llpc", counters={"Ir": 1.0}))
    assert (failed.status, failed.detail, failed.counters) == (
        "WRONG",
        "fpcmp",
        {"Ir": 1.0},
    )
    ok = bench.Result("a", "llpc", counters={"Ir": 1.0})
    bench.merge_result(ok, bench.Result("a", "llpc", status="BUILD", detail="x"))
    assert (ok.status, ok.detail) == ("BUILD", "x")


def test_ratio_bundles() -> None:
    saved = bench.load_saved_results([DYNAMORIO, PERF])
    benchmarks = sorted({r.benchmark for r in saved.results})
    sets = bench.benchmark_sets(benchmarks, saved.external)
    assert sets == {
        "Misc/mandel": "SingleSource",
        "MultiSource/Benchmarks/Olden/bh": "MultiSource",
        "spec/456.hmmer/train.leng100": "spec",
        "zstd/decompress": "zstd",
    }
    summary, *tables = bench.ratio_bundles(saved.results, saved.configs, sets)
    means = {
        (row["ratio"], row["set"]): (row["geomean"], row["benchmarks"], row["below"])
        for row in summary["data"]["rows"]
    }
    assert means == {
        ("llc/llpc cycles", "SingleSource"): (0.25, 1, 1),
        ("llc/llpc cycles", "zstd"): (1.0, 1, 0),
        ("llc/llpc cycles", "all"): (pytest.approx(0.5), 2, 1),
        ("llc/llpc instructions", "SingleSource"): (0.5, 1, 1),
        ("llc/llpc instructions", "zstd"): (1.0, 1, 0),
        ("llc/llpc instructions", "all"): (pytest.approx(math.sqrt(0.5)), 2, 1),
        ("llc/llpc Ir (dynamorio)", "SingleSource"): (0.5, 1, 1),
        ("llc/llpc Ir (dynamorio)", "spec"): (2.0, 1, 0),
        ("llc/llpc Ir (dynamorio)", "all"): (pytest.approx(1.0), 2, 1),
    }
    assert [table["title"] for table in tables] == [
        "llc/llpc cycles, the worst for llpc first",
        "llc/llpc instructions, the worst for llpc first",
        "llc/llpc Ir (dynamorio), the worst for llpc first",
    ]
    ir = tables[2]
    # bh failed to build with llpc, so it has no ratio.
    assert [(row["benchmark"], row["ratio"]) for row in ir["data"]["rows"]] == [
        ("Misc/mandel", 0.5),
        ("spec/456.hmmer/train.leng100", 2.0),
    ]
    assert ir["view"]["sort"] == [{"field": "ratio", "direction": "asc"}]


def test_ratio_bundles_need_two_configs() -> None:
    result = bench.Result("a", "llc", counters={"cycles": 1.0})
    assert bench.ratio_bundles([result], [bench.Config("llc", "llc")], {"a": "x"}) == []


def test_from_json_page(tmp_path: Path) -> None:
    """The page needs neither a toolchain nor the network: the library is
    inlined, here a stand-in with what would end or comment out its script
    element."""
    library = tmp_path / "pivoette.js"
    library.write_text('window.x = "</script><!--";', encoding="utf-8")
    page = tmp_path / "report.html"
    result = subprocess.run(
        [
            sys.executable,
            str(ROOT / "scripts" / "bench.py"),
            "--from-json",
            str(DYNAMORIO),
            "--from-json",
            str(PERF),
            "--html",
            str(page),
            "--inline-pivoette",
            str(library),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert "4 benchmarks, llpc, llc" in result.stderr
    text = page.read_text(encoding="utf-8")
    assert "<script src=" not in text
    assert 'window.x = "<\\/script><\\x21--";' in text
    assert "from bench_report_dynamorio.json, bench_report_perf.json" in text
    assert "BUILD: MultiSource/Benchmarks/Olden/bh [llpc]" in text
    assert "busy (up to 25% of a run)" in text
    titles = [bundle["title"] for bundle in bundles(text)]
    assert titles[:4] == [
        "geometric means of the ratios to llpc "
        "(below 1: benchmarks where llpc counts more)",
        "llc/llpc cycles, the worst for llpc first",
        "llc/llpc instructions, the worst for llpc first",
        "llc/llpc Ir (dynamorio), the worst for llpc first",
    ]
    counters = bundles(text)[4]
    rows = counters["data"]["rows"]
    assert {row["set"] for row in rows} == {
        "SingleSource",
        "MultiSource",
        "spec",
        "zstd",
    }
    # Only llc's of bh, which failed to build with llpc.
    assert [
        (row["config"], row["metric"])
        for row in rows
        if row["benchmark"] == "MultiSource/Benchmarks/Olden/bh"
    ] == [("llc", "Ir")]


def test_from_json_rejects_benchmarks(tmp_path: Path) -> None:
    result = subprocess.run(
        [
            sys.executable,
            str(ROOT / "scripts" / "bench.py"),
            "--from-json",
            str(PERF),
            "--html",
            str(tmp_path / "report.html"),
            "mandel",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 1
    assert "--from-json takes no benchmark names" in result.stderr


def test_saved_results_reject_other_json(tmp_path: Path) -> None:
    other = tmp_path / "diff.json"
    other.write_text("[]", encoding="utf-8")
    with pytest.raises(SystemExit, match=r"not the --json results of bench\.py"):
        bench.load_saved_results([other])
