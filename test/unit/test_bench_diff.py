from __future__ import annotations

import csv
import importlib.util
import json
import sys
from pathlib import Path
from types import ModuleType

import pytest


def _load() -> ModuleType:
    path = Path(__file__).resolve().parents[2] / "scripts" / "bench_diff.py"
    spec = importlib.util.spec_from_file_location("bench_diff", path)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


bench_diff = _load()

ASM = """\
\t.text
\t.globl\tf
\t.type\tf,@function
f:
\t.cfi_startproc
\tmovq\t%rdi, 8(%rsp)
\tjmp\t.LBB0_2
.LBB0_2:
\taddq\t$1, %rax
\tretq
.Lfunc_end0:
\t.size\tf, .Lfunc_end0-f
\t.type\tg,@function
g:
\tretq
.Lfunc_end1:
\t.data
table:
\t.quad\t0
"""


def test_function_stats_counts_each_function() -> None:
    stats = bench_diff.function_stats(ASM)
    assert set(stats) == {"f", "g"}
    f = stats["f"]
    assert (f.insts, f.rsp, f.jmp) == (4, 1, 1)
    assert f.opcodes["retq"] == 1
    assert stats["g"].insts == 1


def test_program_stats_tells_static_functions_apart(tmp_path: Path) -> None:
    (tmp_path / "a.s").write_text(ASM)
    (tmp_path / "b.s").write_text(
        ASM.replace("\tretq\n.Lfunc_end0", "\tretq\n\tretq\n.Lfunc_end0")
    )
    stats = bench_diff.program_stats([tmp_path / "a.s", tmp_path / "b.s"])
    assert stats["a.s:f"].insts == 4
    assert stats["b.s:f"].insts == 5


def test_report_ranks_changed_functions() -> None:
    a = {"p": bench_diff.function_stats(ASM)}
    b = {
        "p": bench_diff.function_stats(
            ASM.replace("\tretq\n.Lfunc_end1", "\tnop\n\tretq\n.Lfunc_end1")
        )
    }
    lines: list[str] = []
    bench_diff.report("a", a, "b", b, a, write=lines.append)
    text = "\n".join(lines)
    assert "1 functions differ (1 longer, 0 shorter)" in text
    assert any(line.split()[:1] == ["+1"] and line.endswith("  g") for line in lines)
    assert "+1  nop (0 -> 1)" in text


def test_report_separates_missing_symbols_and_equal_total_changes() -> None:
    a = {"p": bench_diff.function_stats(ASM)}
    b = {
        "p": bench_diff.function_stats(
            ASM.replace("8(%rsp)", "8(%rbp)").replace("g:", "h:").replace("g,@", "h,@")
        )
    }
    lines: list[str] = []
    bench_diff.report("a", a, "b", b, write=lines.append)
    text = "\n".join(lines)
    assert "functions only in a" in text and "functions only in b" in text
    assert "1 functions differ (0 longer, 0 shorter)" in text
    assert "-1 rsp_store, +1 rbp_store" in text


def test_dynamic_comparison_reuses_instruction_adapter(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    run = tmp_path / "work" / "run-test"
    for config, count in (("a", 10), ("b", 15), ("c", 20)):
        directory = run / config / "program"
        directory.mkdir(parents=True)
        (directory / "exe.callgrind").write_text("profile")
        with (directory / "rows.csv").open("w", newline="") as output:
            csv.writer(output).writerows(
                [
                    ("f", 1, count, "", "movq", "(%rsp),%rax", "movq", "", ""),
                    ("f", 2, count, "", "jne", "1 <f>", "jcc", count - 1, 1),
                ]
            )
    monkeypatch.setattr(bench_diff.bench, "cached_instruction_rows", _cached_rows)
    output = tmp_path / "out.json"
    bench_diff.main(["dynamic", str(run), "--a", "a", "--json", str(output)])
    text = capsys.readouterr().out
    assert "b versus a" in text and "c versus a" in text
    assert "+5 rsp_load" in text
    rows = json.loads(output.read_text())
    assert len(rows) == 6
    assert {r["config"] for r in rows} == {"a", "b", "c"}
    assert next(r for r in rows if r["config"] == "b")["rsp_load"] == 15


def _cached_rows(profile: Path, _exe: Path, _state: Path) -> Path:
    return profile.parent / "rows.csv"
