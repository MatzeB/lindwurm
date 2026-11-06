"""bench.py's --html page from saved --json results (--from-json)."""

from __future__ import annotations

import json
import math
import subprocess
import sys
from copy import deepcopy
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
    suites = bench.benchmark_suites(benchmarks, saved.external)
    assert suites == {
        "Misc/mandel": ("llvm", "SingleSource/Benchmarks/Misc/mandel"),
        "MultiSource/Benchmarks/Olden/bh": (
            "llvm",
            "MultiSource/Benchmarks/Olden/bh",
        ),
        "spec/456.hmmer/train.leng100": ("spec", "456.hmmer/train.leng100"),
        "zstd/decompress": ("zstd", "decompress"),
    }
    summary, *tables = bench.ratio_bundles(saved.results, saved.configs, suites)
    means = {
        (row["ratio"], row["suite"]): (
            row["geomean"],
            row["benchmarks"],
            row["below"],
        )
        for row in summary["data"]["rows"]
    }
    # Per suite, and over all where there are several.
    assert means == {
        ("llc/llpc cycles", "llvm"): (0.25, 1, 1),
        ("llc/llpc cycles", "zstd"): (1.0, 1, 0),
        ("llc/llpc cycles", "all"): (pytest.approx(0.5), 2, 1),
        ("llc/llpc instructions", "llvm"): (0.5, 1, 1),
        ("llc/llpc instructions", "zstd"): (1.0, 1, 0),
        ("llc/llpc instructions", "all"): (pytest.approx(math.sqrt(0.5)), 2, 1),
        ("llc/llpc Ir (dynamorio)", "llvm"): (0.5, 1, 1),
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
    assert [
        (row["suite"], row["benchmark"], row["ratio"]) for row in ir["data"]["rows"]
    ] == [
        ("llvm", "SingleSource/Benchmarks/Misc/mandel", 0.5),
        ("spec", "456.hmmer/train.leng100", 2.0),
    ]
    assert ir["view"]["sort"] == [{"field": "ratio", "direction": "asc"}]


def test_ratio_bundles_need_two_configs() -> None:
    result = bench.Result("a", "llc", counters={"cycles": 1.0})
    configs = [bench.Config("llc", "llc")]
    assert bench.ratio_bundles([result], configs, {"a": ("local", "a")}) == []


def test_benchmark_suites() -> None:
    """One suite per benchmark; the name in it keeps SingleSource or
    MultiSource, and only an external suite's prefix goes."""
    names = [
        "Shootout/fib2",
        "MultiSource/Benchmarks/Olden/bh",
        "Bitcode/Benchmarks/Halide/blur",
        "queens",
        "zstd/level/3",
        "other/name",
    ]
    assert bench.benchmark_suites(names, {"zstd"}) == {
        "Shootout/fib2": ("llvm", "SingleSource/Benchmarks/Shootout/fib2"),
        "MultiSource/Benchmarks/Olden/bh": ("llvm", "MultiSource/Benchmarks/Olden/bh"),
        "Bitcode/Benchmarks/Halide/blur": ("llvm", "Bitcode/Benchmarks/Halide/blur"),
        "queens": ("local", "queens"),
        "zstd/level/3": ("zstd", "level/3"),
        "other/name": ("llvm", "SingleSource/Benchmarks/other/name"),
    }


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
    # One table of every suite, the suite a column in front of the name.
    assert counters["view"]["pivotRows"] == [
        {"field": "suite", "sort": "asc"},
        {"field": "benchmark", "sort": "asc"},
    ]
    assert {(row["suite"], row["benchmark"]) for row in rows} == {
        ("llvm", "SingleSource/Benchmarks/Misc/mandel"),
        ("llvm", "MultiSource/Benchmarks/Olden/bh"),
        ("spec", "456.hmmer/train.leng100"),
        ("zstd", "decompress"),
    }
    # Only llc's of bh, which failed to build with llpc.
    assert [
        (row["config"], row["metric"])
        for row in rows
        if row["benchmark"] == "MultiSource/Benchmarks/Olden/bh"
    ] == [("llc", "Ir")]
    # The script that shortens long names knows those with a directory.
    assert (
        'new Set(["456.hmmer/train.leng100", "MultiSource/Benchmarks/Olden/bh", '
        '"SingleSource/Benchmarks/Misc/mandel"])' in text
    )


def test_html_count_formats_keep_numeric_data(tmp_path: Path) -> None:
    saved = bench.load_saved_results([DYNAMORIO, PERF])
    saved.results[0].static["insts"] = 1_234_567
    saved.results[0].instruction_summary = [
        {"scope": "benchmark", **dict.fromkeys(bench.asm_summary.CATEGORIES, 1_234_567)}
    ]
    original = deepcopy(saved.results)
    inputs = [path.read_bytes() for path in (DYNAMORIO, PERF)]
    page = tmp_path / "report.html"
    bench.write_html_report(
        page,
        saved.results,
        saved.configs,
        bench.saved_events(saved.results),
        set(),
        external=saved.external,
    )
    tables = bundles(page.read_text(encoding="utf-8"))
    count_columns = {"value", "base", "other", "benchmarks", "below"}
    for table in tables:
        for column in table["view"]["columns"]:
            if column["id"] in count_columns:
                assert column["format"] == {
                    "fnName": "integer",
                    "options": {"locale": "en-US"},
                }
            elif column["id"] in {"ratio", "geomean"}:
                assert column["format"] == {"options": {"decimals": 3}}
        for row in table["data"]["rows"]:
            for field in count_columns & row.keys():
                assert isinstance(row[field], (int, float))
    by_title = {table["title"]: table for table in tables}
    assert "executed instruction classes (not cycles)" in by_title
    assert any(title.startswith("code size of functions:") for title in by_title)
    static = by_title["static: instructions / jmp / (%rsp) accesses"]
    assert any(row["value"] == 1_234_567 for row in static["data"]["rows"])
    axis = static["view"]["pivotColumns"][1]
    assert [member["compute"] for member in axis["computed"]] == [
        r"base ? (other / base).toFixed(2).replace(/^0\./, '.') : null"
    ]
    counters = next(table for table in tables if table["title"].startswith("counters"))
    assert counters["view"]["columns"][0]["factor"] == 1e-6
    assert saved.results == original
    assert [path.read_bytes() for path in (DYNAMORIO, PERF)] == inputs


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
