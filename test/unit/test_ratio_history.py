from __future__ import annotations

import json
from pathlib import Path

import pytest

from scripts import ratio_history as rh


def context(tmp_path: Path, name: str = "round/benchmark.json") -> rh.Context:
    path = tmp_path / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("{}", encoding="utf-8")
    return rh.Context(path, tmp_path, [], {})


def test_pairing_and_failure(tmp_path: Path) -> None:
    ctx = context(tmp_path)
    data: rh.Record = {
        "configs": [
            {"label": "candidate", "kind": "llpc"},
            {"label": "reference", "kind": "llc"},
        ],
        "results": [
            {
                "benchmark": "Misc/foo",
                "config": "candidate",
                "status": "ok",
                "counters": {"cycles": 60, "Ir": 120},
            },
            {
                "benchmark": "Misc/foo",
                "config": "reference",
                "status": "ok",
                "counters": {"cycles": 40, "Ir": 100},
            },
            {
                "benchmark": "Misc/bad",
                "config": "candidate",
                "status": "WRONG",
                "counters": {"cycles": 20, "Ir": 20},
            },
            {
                "benchmark": "Misc/bad",
                "config": "reference",
                "status": "ok",
                "counters": {"cycles": 10, "Ir": 10},
            },
        ],
    }
    rows = {r.workload: r for r in rh.bench_adapter(ctx, data).rows}
    assert rows["Misc/foo"].cycles_ratio == 1.5
    assert rows["Misc/foo"].ir_ratio == 1.2
    assert rows["Misc/foo"].configuration == "candidate"
    assert rows["Misc/bad"].llpc_status == "WRONG"
    assert rows["Misc/bad"].ir_ratio is None
    assert rows["Misc/bad"].cycles_ratio is None


def test_no_base_new_guess(tmp_path: Path) -> None:
    result = rh.bench_adapter(
        context(tmp_path),
        {
            "configs": [
                {"label": "base", "kind": "llpc"},
                {"label": "new", "kind": "llpc"},
            ],
            "results": [],
        },
    )
    assert not result.rows
    assert "no identifiable" in result.reason


@pytest.mark.parametrize(
    "column", ["cycles_llpc_llc", "cycles_llpc_over_llc", "cycles_ratio"]
)
def test_ratio_columns(tmp_path: Path, column: str) -> None:
    result = rh.ratio_records_adapter(
        context(tmp_path),
        [{"workload": "Misc/foo", column: "1.25", "Ir_llpc_llc": "0.8"}],
        {},
    )
    assert result.rows[0].cycles_ratio == 1.25
    assert result.rows[0].ir_ratio == 0.8


def test_raw_counters_and_missing_are_not_zero(tmp_path: Path) -> None:
    result = rh.ratio_records_adapter(
        context(tmp_path),
        [
            {
                "workload": "zstd/ref",
                "llpc_cycles": "1,200",
                "llc_cycles": "1,000",
                "llpc_Ir": "5",
                "llc_Ir": "0",
            }
        ],
        {},
    )
    assert result.rows[0].cycles_ratio == 1.2
    assert result.rows[0].ir_ratio is None


def test_perf_instructions_not_profiler_ir(tmp_path: Path) -> None:
    assert not rh.ratio_records_adapter(
        context(tmp_path),
        [{"workload": "foo", "instructions_llpc_over_llc": "1.2"}],
        {},
    ).rows


def test_scope_and_static_exclusion(tmp_path: Path) -> None:
    items: list[rh.Record] = [
        {
            "benchmark": "Misc/foo",
            "config": "llpc",
            "scope": "function",
            "function": "bar",
            "instructions": 80,
        },
        {
            "benchmark": "Misc/foo",
            "config": "llc",
            "scope": "function",
            "function": "bar",
            "instructions": 100,
        },
    ]
    result = rh.class_rows_adapter(context(tmp_path, "round/dynamic.json"), items)
    assert result.rows[0].metric_scope == "function image instructions"
    assert result.rows[0].ir_ratio == 0.8
    assert not rh.class_rows_adapter(context(tmp_path, "round/static.json"), items).rows


def test_workload_aliases_preserve_underscores() -> None:
    assert rh.normal_workload("SingleSource/Benchmarks/Misc/flops-5") == (
        "llvm-test-suite",
        "Misc/flops-5",
    )
    assert (
        rh.normal_workload("Adobe-C++_simple_types_constant_folding")[1]
        == "Adobe-C++/simple_types_constant_folding"
    )
    assert rh.normal_workload("MultiSource_Applications_lua")[1] == "Applications/lua"
    assert (
        rh.normal_workload("spec2006redist/403.gcc/test.cccp")[0] == "spec2006-redist"
    )


def test_machine_is_not_target_and_mixed_is_unknown() -> None:
    assert rh.machine_from("znver4 IR cross compiled on i5-1340P") == "laptop"
    assert rh.machine_from("EPYC Rome; half 2 EPYC Genoa") == "unknown"
    assert rh.machine_from("AMD EPYC-Genoa Processor") == "vultr-1 Genoa"


def test_utc_dates() -> None:
    assert rh.date_value("2026-11-01T23:00:00-07:00") == "2026-11-02T06:00:00Z"
    assert rh.date_value("2026-10-01 13:14 UTC") == "2026-10-01T13:14:00Z"


def test_dedupe_keeps_setup_and_configuration(tmp_path: Path) -> None:
    row = rh.base_row(context(tmp_path), {}, "foo")
    rows = [
        rh.replace(row, ir_ratio=1.1),
        rh.replace(row, cycles_ratio=1.2),
        rh.replace(row, machine="laptop", ir_ratio=1.1),
        rh.replace(row, machine="vultr-1 Genoa", ir_ratio=1.3),
        rh.replace(row, configuration="experiment", ir_ratio=1.4),
    ]
    result, _ = rh.deduplicate(rows)
    assert any(r.machine == "laptop" for r in result)
    assert any(r.machine == "vultr-1 Genoa" for r in result)
    assert any(r.configuration == "experiment" for r in result)
    assert rh.deduplicate(rows[:2])[0][0].cycles_ratio == 1.2
    assert rh.deduplicate(rows[:2])[0][0].ir_ratio == 1.1


def test_round_html_direction(tmp_path: Path) -> None:
    headers = [
        "Suite",
        "Workload",
        "llpc instructions",
        "llc/llpc",
        "prev",
        "llpc cycles",
        "llc/llpc",
        "prev",
        "spread",
        "llpc bytes",
        "llc/llpc",
        "prev",
        "whole process",
    ]
    cells = ["llvm", "Misc/foo", "10", "2", "", "10", "0.5", "", "", "", "", "", "4"]
    text = (
        '<table id="t-programs"><tr>'
        + "".join(f"<th>{h}</th>" for h in headers)
        + "</tr><tr>"
        + "".join(f"<td>{v}</td>" for v in cells)
        + "</tr></table>"
    )
    result = rh.round_html_adapter(context(tmp_path), text)
    assert result.rows[0].ir_ratio == 0.25
    assert result.rows[0].cycles_ratio == 2
    assert result.rows[1].ir_ratio == 0.5
    assert result.rows[1].metric_scope == "image instructions"


def test_no_raw_or_symlink_reads(tmp_path: Path) -> None:
    ctx = context(tmp_path)
    (tmp_path / "state-link").symlink_to(
        "/home/matze/llparse_bench_state", target_is_directory=True
    )
    raw = tmp_path / "profile.dynamorio.d"
    raw.mkdir()
    (raw / "results.json").write_text("not JSON", encoding="utf-8")
    ctx.path.write_text(json.dumps({"results": [], "configs": []}), encoding="utf-8")
    paths = list(rh.paths_below(tmp_path, tmp_path / "out"))
    assert paths == [ctx.path]
    assert rh.excluded(tmp_path / "0_test.instructions.csv")


def test_embedded_json_cannot_close_script(tmp_path: Path) -> None:
    row = rh.base_row(context(tmp_path), {}, "</script><b>unsafe</b>")
    rh.write_outputs([row], "coverage", tmp_path / "out")
    text = (tmp_path / "out/ratio_history.html").read_text(encoding="utf-8")
    assert "</script><b>unsafe" not in text
    assert "\\u003c/script>" in text


def test_multiple_configurations_do_not_share_guessed_commit(tmp_path: Path) -> None:
    ctx = context(tmp_path)
    ctx.metadata[ctx.path.parent / "frozen-compilers.json"] = (
        '{"base":{"commit":"1234abcd"},"new":{"commit":"5678abcd"}}'
    )
    assert rh.configuration_commit(ctx, {}, "base") == "1234abcd"
    assert rh.configuration_commit(ctx, {}, "new") == "5678abcd"
    assert rh.configuration_commit(ctx, {}, "experiment") is None


def test_suite_hint_and_pgo_mode(tmp_path: Path) -> None:
    row = rh.base_row(
        context(tmp_path, "codex11_zstd_lead/workloads.csv"),
        {"pgo": {"mode": "train"}, "lto": "thin"},
        "ref",
    )
    assert row.suite == "zstd"
    assert row.workload == "zstd/ref"
    assert row.mode == "pgo-thin"


def test_missing_mode_is_not_assumed_plain(tmp_path: Path) -> None:
    assert rh.base_row(context(tmp_path), {}, "foo").mode == "unknown"
    assert (
        rh.base_row(
            context(tmp_path), {"command": "scripts/bench.py -c llpc -c llc"}, "foo"
        ).mode
        == "plain"
    )
