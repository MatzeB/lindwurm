"""bench.py's --html page from saved --json results (--from-json)."""

from __future__ import annotations

import json
import re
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


def _table() -> tuple[Any, list[Any]]:
    saved = bench.load_saved_results([DYNAMORIO, PERF])
    benchmarks = sorted({r.benchmark for r in saved.results})
    suites = bench.benchmark_suites(benchmarks, saved.external)
    events = bench.saved_events(saved.results)
    return bench.workload_table(
        saved.results, saved.configs, suites, events, set()
    ), saved.configs


def test_workload_table() -> None:
    table, _configs = _table()
    assert table.ratios == ["cycles", "Ir", "instructions"]
    assert table.events == ["cycles", "Ir", "instructions", "branch-misses"]
    assert table.modes == ["plain"]
    rows = {row["benchmark"]: row for row in table.rows}
    mandel = rows["SingleSource/Benchmarks/Misc/mandel"]
    assert (mandel["r1_cycles"], mandel["r1_Ir"], mandel["r1_instructions"]) == (
        0.25,
        0.5,
        0.5,
    )
    assert (mandel["c0_cycles"], mandel["c1_cycles"]) == (4000.0, 1000.0)
    assert mandel["c0_branch_misses"] == 10.0
    assert (mandel["c0_executed_bytes"], mandel["c0_compile"]) == (8000, 0.5)
    # Flagged by cycles, the first ratio: llpc is slower.
    assert (mandel["slower1"], mandel["faster1"]) == (1, 0)
    assert mandel["noise"] == pytest.approx(0.05)
    assert mandel["disturbed"] == 0.25
    # bh failed to build with llpc: no ratio, llc's counts, the failure.
    bh = rows["MultiSource/Benchmarks/Olden/bh"]
    assert not any(key.startswith("r1_") for key in bh)
    assert "slower1" not in bh and bh["c1_Ir"] == 500.0
    assert bh["status"].startswith("llpc BUILD") and bh["failed"] == 1
    # The suites by name, in each the worst ratio for llpc first and
    # workloads without one last.
    assert [(row["suite"], row["benchmark"]) for row in table.rows] == [
        ("llvm", "SingleSource/Benchmarks/Misc/mandel"),
        ("llvm", "MultiSource/Benchmarks/Olden/bh"),
        ("spec", "456.hmmer/train.leng100"),
        ("zstd", "decompress"),
    ]


def test_summary_and_workload_bundles() -> None:
    """Two tables: per suite the geometric means of cycles and Ir, as a
    chart, and every workload, its ratios as mini-bars and flags."""
    table, configs = _table()
    summary = bench.summary_bundle(table, configs)
    # A chart: suites by name, a bar per mode, a panel for cycles and Ir.
    assert summary["display"]["as"] == "chart"
    assert summary["view"]["pivotRows"] == [{"field": "suite", "sort": "asc"}]
    assert summary["view"]["pivotColumns"] == [{"field": "mode"}]
    columns = summary["view"]["columns"]
    # The geometric mean is the bar, the lowest and highest workload its
    # whisker.
    assert [(c["id"], c["source"], c["agg"]) for c in columns] == [
        ("g1_cycles", "r1_cycles", "geomean"),
        ("min1_cycles", "r1_cycles", "min"),
        ("max1_cycles", "r1_cycles", "max"),
        ("g1_Ir", "r1_Ir", "geomean"),
        ("min1_Ir", "r1_Ir", "min"),
        ("max1_Ir", "r1_Ir", "max"),
    ]
    assert columns[0]["label"] == "cycles llc/llpc"
    assert columns[1]["label"] == "cycles min"
    # The whiskers start hidden; the hover readout lists them either way.
    assert summary["display"]["chart"]["marks"] == dict.fromkeys(
        ["min1_cycles", "max1_cycles", "min1_Ir", "max1_Ir"], "none"
    )
    assert summary["display"]["chart"]["baseline"] == 1
    assert summary["display"]["chart"]["barOrder"] == ["plain"]
    workloads = bench.workloads_bundle(table, configs)
    ids = [column["id"] for column in workloads["view"]["columns"]]
    assert ids[:6] == [
        "suite",
        "benchmark",
        "r1_cycles",
        "r1_Ir",
        "flags",
        "r1_instructions",
    ]
    assert ids[6:9] == ["c0_cycles", "c1_cycles", "c0_Ir"]
    assert ids[-2:] == ["status", "profiler"]
    assert "sort" not in workloads["view"]
    assert workloads["display"]["indexColumns"] == 2
    flags = workloads["view"]["columns"][4]
    labels = [flag["label"] for flag in flags["render"]["options"]["flags"]]
    assert labels == [
        "llpc slower",
        "llpc faster",
        "cycles vs Ir",
        "noisy",
        "disturbed",
        "failed",
    ]
    assert workloads["meta"]["c0_cycles"] == {"scale": ["mega"], "kind": ["count"]}


def test_modes_stay_apart(tmp_path: Path) -> None:
    """A plain and a PGO+ThinLTO run of the same programs merge into one page
    with the mode as the outer index, not into one result."""
    data = json.loads(PERF.read_text(encoding="utf-8"))
    data["lto"] = "thin"
    data["pgo"] = {"mode": "train", "programs": {}}
    for item in data["results"]:
        item["counters"] = {"cycles": 2 * item["counters"]["cycles"]}
    pgo = tmp_path / "pgo.json"
    pgo.write_text(json.dumps(data), encoding="utf-8")
    saved = bench.load_saved_results([PERF, pgo])
    by = {(r.mode, r.benchmark, r.config): r for r in saved.results}
    assert by["plain", "Misc/mandel", "llpc"].counters["cycles"] == 4000.0
    assert by["PGO+ThinLTO", "Misc/mandel", "llpc"].counters == {"cycles": 8000.0}
    suites = bench.benchmark_suites(
        sorted({r.benchmark for r in saved.results}), saved.external
    )
    table = bench.workload_table(
        saved.results, saved.configs, suites, ("cycles",), set()
    )
    assert table.modes == ["plain", "PGO+ThinLTO"]
    assert [row["mode"] for row in table.rows] == ["plain"] * 2 + ["PGO+ThinLTO"] * 2
    # In the summary, a bar per mode rather than a row.
    summary = bench.summary_bundle(table, saved.configs)
    assert summary["view"]["pivotColumns"] == [{"field": "mode"}]
    assert summary["display"]["chart"]["barOrder"] == ["plain", "PGO+ThinLTO"]
    workloads = bench.workloads_bundle(table, saved.configs)
    assert workloads["view"]["columns"][0] == {"id": "mode"}
    assert workloads["display"]["indexColumns"] == 3


def test_saved_mode_from_command(tmp_path: Path) -> None:
    """A copy of a --json file that kept the command but not the lto and pgo
    records still gives its results their build mode."""
    data = json.loads(PERF.read_text(encoding="utf-8"))
    data["command"] += " --lto thin --pgo train"
    copy = tmp_path / "copy.json"
    copy.write_text(json.dumps(data), encoding="utf-8")
    saved = bench.load_saved_results([copy])
    assert {r.mode for r in saved.results} == {"PGO+ThinLTO"}
    # The records win where they are kept, and --pgo off is no PGO.
    assert bench.saved_build_mode({"command": "x --pgo=off", "lto": "full"}) == (
        "FullLTO"
    )
    assert bench.saved_build_mode({"command": "x --pgo path:a.profdata"}) == "PGO"
    assert (
        bench.saved_build_mode({"command": "x --pgo train", "pgo": {"mode": "train"}})
        == "PGO"
    )
    assert bench.saved_build_mode({}) == "plain"


def test_build_mode() -> None:
    assert bench.build_mode("off", None) == "plain"
    assert bench.build_mode("thin", None) == "ThinLTO"
    assert bench.build_mode("full", {"mode": "train"}) == "PGO+FullLTO"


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
    summary, workloads = bundles(text)
    assert summary["title"] == "per suite: geometric means of the ratios to llpc"
    assert workloads["title"] == "workloads: ratios to llpc, flags, then the counts"
    # One table of every suite, the suite a column in front of the name.
    assert {(row["suite"], row["benchmark"]) for row in workloads["data"]["rows"]} == {
        ("llvm", "SingleSource/Benchmarks/Misc/mandel"),
        ("llvm", "MultiSource/Benchmarks/Olden/bh"),
        ("spec", "456.hmmer/train.leng100"),
        ("zstd", "decompress"),
    }
    # The editor opens on demand, its Edit button above the table.
    assert (
        '<pivoette-editor for="table0"></pivoette-editor>\n<pivoette-table id="table0">'
        in text
    )
    # The workload table is as tall as its rows and as wide as its columns:
    # the page scrolls, not the table.
    assert workloads["height"] == "none"
    assert "#table1{width:max-content;min-width:100%}" in text
    # A checkbox shows the summary's whiskers, off at first.
    assert "<input type=checkbox id=ranges>" in text
    assert 'const ids=["min1_cycles", "max1_cycles", "min1_Ir", "max1_Ir"];' in text
    # The page's colours reach the tables through Pivoette's inputs.
    assert "--pivoette-bg:var(--bg)" in text
    # The script that shortens long names knows those with a directory.
    assert (
        'new Set(["456.hmmer/train.leng100", "MultiSource/Benchmarks/Olden/bh", '
        '"SingleSource/Benchmarks/Misc/mandel"])' in text
    )


def test_html_count_formats_keep_numeric_data(tmp_path: Path) -> None:
    saved = bench.load_saved_results([DYNAMORIO, PERF])
    saved.results[0].static["insts"] = 1_234_567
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
    assert len(tables) == 2
    for table in tables:
        for column in table["view"]["columns"]:
            ident = str(column["id"])
            if re.fullmatch(r"[gr]\d+_\w+", ident):
                assert column["format"] == {"options": {"decimals": 3}}
            elif re.fullmatch(r"c\d+_(?!compile)\w+|workloads|slower1|faster1", ident):
                assert column["format"] == {
                    "fnName": "integer",
                    "options": {"locale": "en-US"},
                }, ident
        for row in table["data"]["rows"]:
            for field, value in row.items():
                if re.fullmatch(r"[rc]\d+_\w+", field):
                    assert isinstance(value, (int, float))
    workloads = tables[1]
    assert any(
        row.get("c0_static_insts") == 1_234_567 for row in workloads["data"]["rows"]
    )
    cycles = next(c for c in workloads["view"]["columns"] if c["id"] == "c0_cycles")
    assert cycles["factor"] == 1e-6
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
