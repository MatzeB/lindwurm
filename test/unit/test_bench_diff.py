from __future__ import annotations

import csv
import importlib.util
import json
import sys
from collections import Counter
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


@pytest.mark.parametrize(
    ("name", "parent"),
    [
        ("f.constprop.2", "f"),
        ("f.isra.10.part.3.cold", "f"),
        ("f.cold.1", "f"),
        ("a.s:f.part.0.constprop.1", "a.s:f"),
        ("name.with.dots.isra.1", "name.with.dots"),
        ("f.constprop", "f.constprop"),
        ("f.constprop.x", "f.constprop.x"),
        ("f.cold.helper", "f.cold.helper"),
        ("f.llvm.123", "f.llvm.123"),
        ("f", "f"),
    ],
)
def test_normalize_function_name(name: str, parent: str) -> None:
    assert bench_diff.normalize_function_name(name) == parent


def test_normalization_sums_clones_cold_fragments_and_bytes() -> None:
    rows = [
        bench_diff.asm_summary.Instruction("f", 0, 2, "", "ret", "", size=1),
        bench_diff.asm_summary.Instruction(
            "f.isra.0", 1, 7, "", "movq", "(%rsp),%rax", size=4
        ),
        bench_diff.asm_summary.Instruction(
            "f.isra.0.cold", 5, 3, "", "ret", "", size=1
        ),
    ]
    original = bench_diff.asm_summary.summarize(rows)
    merged = bench_diff.normalize_functions(original)
    assert set(merged) == {"f"}
    assert merged["f"].counts == bench_diff.asm_summary.total(original.values()).counts
    assert merged["f"].opcodes == Counter(ret=5, movq=7)
    assert len(original) == 3


def test_static_normalization_precedes_duplicate_unit_qualification(
    tmp_path: Path,
) -> None:
    (tmp_path / "a.s").write_text(ASM)
    (tmp_path / "b.s").write_text(
        ASM.replace("f,", "f.isra.0,").replace("f:", "f.isra.0:")
    )
    stats = bench_diff.program_stats(
        [tmp_path / "a.s", tmp_path / "b.s"], normalize=True
    )
    assert stats["a.s:f"].insts == stats["b.s:f"].insts == 4
    assert "f" not in stats


def test_static_normalization_is_optional_and_reaches_json(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    run = tmp_path / "run"
    for config, text in (
        ("a", ASM),
        ("b", ASM.replace("f,", "f.constprop.0,").replace("f:", "f.constprop.0:")),
    ):
        directory = run / config / "program"
        directory.mkdir(parents=True)
        (directory / "unit.s").write_text(text)
    raw = bench_diff.run_directory(run, "b", [])
    assert "f.constprop.0" in raw["program"]
    output = tmp_path / "normalized.json"
    bench_diff.main(["run", str(run), "--normalize-functions", "--json", str(output)])
    rows = json.loads(output.read_text())
    assert {r["function"] for r in rows if r["scope"] == "function"} == {"f", "g"}
    assert "function boundaries may still differ" in capsys.readouterr().out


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
    assert "-1 rsp_store (-25.0%), +1 rbp_store (+25.0%)" in text


@pytest.mark.parametrize("exact", [False, True])
@pytest.mark.parametrize("suffix", ["callgrind", "dynamorio", "profile"])
@pytest.mark.parametrize("normalize", [False, True])
def test_dynamic_comparison_reuses_instruction_adapter(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    exact: bool,
    suffix: str,
    normalize: bool,
) -> None:
    run = tmp_path / "work" / "run-test"
    for config, count in (("a", 10_000), ("b", 15_000), ("c", 20_000)):
        directory = run / config / "program"
        directory.mkdir(parents=True)
        (directory / f"exe.{suffix}").write_text("profile")
        with (directory / "rows.csv").open("w", newline="") as output:
            csv.writer(output).writerows(
                [
                    (
                        "f.isra.0" if normalize else "f",
                        1,
                        count,
                        "",
                        "movq",
                        "(%rsp),%rax",
                        "movq",
                        "",
                        "",
                    ),
                    (
                        "f.isra.0.cold" if normalize else "f",
                        2,
                        count,
                        "",
                        "jne",
                        "1 <f>",
                        "jcc",
                        count - 1,
                        1,
                    ),
                ]
            )
    monkeypatch.setattr(bench_diff.bench, "cached_instruction_rows", _cached_rows)
    output = tmp_path / "out.json"
    bench_diff.main(
        [
            "dynamic",
            str(run),
            "--a",
            "a",
            "--json",
            str(output),
            *(["--exact"] if exact else []),
            *(["--normalize-functions"] if normalize else []),
        ]
    )
    text = capsys.readouterr().out
    assert "b versus a" in text and "c versus a" in text
    assert "+5,000 rsp_load (+25.0%)" in text
    assert ("20.0k" in text) is not exact
    assert "20,000" in text
    rows = json.loads(output.read_text())
    assert len(rows) == 6
    assert {r["config"] for r in rows} == {"a", "b", "c"}
    assert {r["function"] for r in rows if r["scope"] == "function"} == {"f"}
    assert next(r for r in rows if r["config"] == "b")["rsp_load"] == 15_000


def _cached_rows(profile: Path, _exe: Path, _state: Path) -> Path:
    return profile.parent / "rows.csv"


def test_report_percentages_use_scope_instruction_budget() -> None:
    a_hot = bench_diff.FunctionStats(
        Counter(instructions=1_000_000, rsp_load=1000), Counter(mov=999_001, nop=999)
    )
    b_hot = bench_diff.FunctionStats(
        Counter(instructions=900_000, rsp_load=3000), Counter(mov=900_000)
    )
    cold = bench_diff.FunctionStats(Counter(instructions=1_000_000))
    a, b = {"p": {"hot": a_hot, "cold": cold}}, {"p": {"hot": b_hot, "cold": cold}}
    lines: list[str] = []
    bench_diff.report("a", a, "b", b, a, write=lines.append)
    text = "\n".join(lines)
    assert "-100,000 (-5.0%)" in text  # Totals include the cold function.
    assert "-100,000 (-10.0%)" in text  # Function denominator is its own total.
    assert "+2,000 rsp_load (+0.1%)" in text
    assert "+2,000 rsp_load (+0.2%)" in text  # Never +200% of old loads.
    assert "-999  nop (999 -> 0) (-<0.1%)" in text
    assert "-99,001  mov (999,001 -> 900,000) (-5.0%)" in text


def test_report_zero_baselines_new_classes_and_large_counts() -> None:
    big = 80_744_928_305
    old = bench_diff.FunctionStats(Counter(instructions=big))
    new = bench_diff.FunctionStats(
        Counter(instructions=big + 1_000_000, push=1_000_000)
    )
    empty = bench_diff.FunctionStats()
    lines: list[str] = []
    bench_diff.report(
        "a",
        {"p": {"hot": old, "empty": empty}},
        "b",
        {"p": {"hot": new, "empty": new, "new": new}},
        {"p": {"hot": empty}},
        write=lines.append,
    )
    text = "\n".join(lines)
    assert "80,744,928,305" in text
    assert "+1,000,000 push (+0.0%)" in text  # New class uses instruction budget.
    assert "+80,745,928,305 (n/a)" in text  # Empty function and llc baseline.
    assert "80,745,928,305  new" in text
    assert "classes, B - A:" in text


@pytest.mark.parametrize("mode", ["run", "compile", "dynamic"])
def test_help_defines_exact_and_percentages(
    mode: str, capsys: pytest.CaptureFixture[str]
) -> None:
    with pytest.raises(SystemExit) as error:
        bench_diff.main([mode, "--help"])
    assert error.value.code == 0
    text = " ".join(capsys.readouterr().out.split())
    assert "--exact" in text
    assert "Class/stack/jump deltas use total instructions" in text
    assert "Zero baselines: n/a" in text


def _profiled(loop: int, padding: int) -> dict[str, dict[str, object]]:
    """A program of a 2-byte instruction run `loop` times and a 10-byte nop
    run `padding` times."""
    asm_summary = bench_diff.asm_summary
    rows = [
        asm_summary.Instruction("f", 0, loop, "", "addl", "%ecx,%eax", size=2),
        asm_summary.Instruction("f", 2, padding, "", "nopw", "", size=10),
    ]
    return {"p": asm_summary.summarize(rows)}


def test_dynamic_totals_show_executed_bytes_and_padding() -> None:
    lines: list[str] = []
    bench_diff.report("a", _profiled(10, 1), "b", _profiled(8, 1), write=lines.append)
    # Instructions count the padding, bytes do not.
    assert lines[1:7] == [
        "             insts      (%rsp)         jmp        bytes     padding",
        "a               11           0           0           20           1",
        "b                9           0           0           16           1",
        "B - A  -2 (-18.2%)  +0 (+0.0%)  +0 (+0.0%)  -4 (-20.0%)  +0 (+0.0%)",
        "B/A          0.818           -           -        0.800       1.000",
        "bytes: executed bytes of the instructions but padding (alignment nops)",
    ]
    # --include-padding: bytes count the padding's 10 bytes too.
    lines.clear()
    bench_diff.report(
        "a", _profiled(10, 1), "b", _profiled(8, 1), padding=True, write=lines.append
    )
    assert lines[2:7] == [
        "a               11           0           0           30           1",
        "b                9           0           0           26           1",
        "B - A  -2 (-18.2%)  +0 (+0.0%)  +0 (+0.0%)  -4 (-13.3%)  +0 (+0.0%)",
        "B/A          0.818           -           -        0.867       1.000",
        "bytes: executed bytes of the instructions, padding (alignment nops) too",
    ]
    # Assembly has no encoded lengths, and the table no byte columns.
    lines.clear()
    static = {"p": bench_diff.function_stats(ASM)}
    bench_diff.report("a", static, "b", static, write=lines.append)
    assert lines[1].split() == ["insts", "(%rsp)", "jmp"]
