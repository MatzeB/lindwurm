"""Profiler protocol tests and live gates for the default locked Nix client."""

from __future__ import annotations

import json
import platform
import shutil
import subprocess
from pathlib import Path

import pytest

from scripts import asm_summary, bench, dynamorio

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture(scope="module")
def _tools() -> dynamorio.Tools:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("DynamoRIO package targets x86-64 Linux")
    if not all(shutil.which(tool) for tool in ("nix", "clang", "objdump")):
        pytest.skip("requires Nix, clang and objdump")
    try:
        return dynamorio.setup()
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        pytest.skip(f"DynamoRIO build unavailable: {error}")


def compile_fixture(
    tmp_path: Path, name: str, *, pie: bool = True
) -> tuple[Path, bench.Benchmark]:
    source = ROOT / f"test/unit/inputs/{name}.ll"
    exe = tmp_path / "program"
    result = subprocess.run(
        [
            shutil.which("clang") or "clang",
            "-O0" if name in ("bench_jumps", "bench_threads") else "-O1",
            "-Wno-unused-command-line-argument",
            "-pthread",
            "-pie" if pie else "-no-pie",
            str(source),
            "-o",
            str(exe),
        ],
        capture_output=True,
        text=True,
        env=bench.CLANG_ENV,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    return exe, bench.Benchmark(name, source)


@pytest.mark.parametrize("pie", [True, False])
def test_fork_exec_threads(tmp_path: Path, _tools: dynamorio.Tools, pie: bool) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_processes", pie=pie)
    total = bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    profile = exe.with_suffix(".dynamorio")
    manifest = json.loads(profile.read_text())
    rows = bench.instruction_rows(profile, exe)
    assert sum(row[2] for row in rows if row[0] == "known_work") == 20
    assert len(manifest["profiles"]) == 4
    assert {part["reason"] for part in manifest["profiles"]} == {"exit", "pre-exec"}
    assert total > sum(row[2] for row in rows) > 20
    assert bench.cached_dynamorio(benchmark, exe, tmp_path / "state") == total
    if shutil.which("valgrind"):
        bench.cached_callgrind(benchmark, exe, tmp_path / "state")
        assert rows == bench.instruction_rows(exe.with_suffix(".callgrind"), exe)


def test_failed_exec_and_expected_exit(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_exec_fail")
    benchmark.args = ("seven",)
    with pytest.raises(RuntimeError, match="exited 7, expected 0"):
        bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state", 7)
    profile = exe.with_suffix(".dynamorio")
    rows = bench.instruction_rows(profile, exe)
    assert sum(row[2] for row in rows if row[0] == "known_work") == 12
    assert len(json.loads(profile.read_text())["profiles"]) == 3


def test_branches_and_shared_rows(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_jumps")
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    rows = bench.cached_instruction_rows(
        exe.with_suffix(".dynamorio"), exe, tmp_path / "state"
    )
    counts = asm_summary.summarize(asm_summary.read_instruction_rows(rows))[
        "countdown"
    ].counts
    assert counts["conditional_taken"] == 5
    assert counts["conditional_fallthrough"] == 1
    assert counts["conditional_unrecorded"] == 0
    if shutil.which("valgrind"):
        bench.cached_callgrind(benchmark, exe, tmp_path / "state")
        cg = bench.instruction_rows(exe.with_suffix(".callgrind"), exe)
        dr = bench.instruction_rows(exe.with_suffix(".dynamorio"), exe)
        assert cg == dr


def test_code_bytes(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    if not shutil.which("llc"):
        pytest.skip("requires llc")
    source = ROOT / "test/unit/inputs/bench_code_bytes.ll"
    assembly = tmp_path / "program.s"
    compiled = bench.run(
        ["llc", "-O3", "-relocation-model=pic", str(source), "-o", str(assembly)]
    )
    assert compiled.returncode == 0, compiled.stderr
    benchmark = bench.Benchmark("bench_code_bytes", source)
    exe = bench.link(benchmark, [assembly])
    sizes = bench.object_code_sizes(benchmark, [assembly], exe)
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    rows = bench.cached_instruction_rows(
        exe.with_suffix(".dynamorio"), exe, tmp_path / "state"
    )
    instructions = asm_summary.read_instruction_rows(rows)
    asm_summary.count_executed(sizes, instructions)
    # The counts bench_code_bytes.ll states; the padding ran but does not count.
    assert sizes["spin"] == asm_summary.CodeSize(6, 11, 15, 29)
    assert asm_summary.summarize(instructions)["spin"].counts["padding"] > 0
    sizes = bench.object_code_sizes(benchmark, [assembly], exe, padding=True)
    asm_summary.count_executed(sizes, instructions, padding=True)
    assert sizes["spin"] == asm_summary.CodeSize(9, 32, 17, 41)


def test_rep_policy(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_rep")
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    rows = bench.instruction_rows(exe.with_suffix(".dynamorio"), exe)
    assert [row[2] for row in rows if row[3] == "rep"] == [1]
    if shutil.which("valgrind"):
        bench.cached_callgrind(benchmark, exe, tmp_path / "state")
        rows = bench.instruction_rows(exe.with_suffix(".callgrind"), exe)
        assert [row[2] for row in rows if row[3] == "rep"] == [17]


def test_child_image_attribution(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Different exec images can have overlapping offsets; never merge them.
    exe = Path(shutil.which("python") or "/bin/true")
    segment = tmp_path / "child.csv"
    segment.write_text("offset,count,taken,fallthrough\n0x100,999,,\n")
    profile = tmp_path / "manifest"
    profile.write_text(
        json.dumps(
            {
                "profiler": "dynamorio",
                "executable": "/parent",
                "profiles": [{"image": "/child", "file": segment.name}],
            }
        )
    )
    monkeypatch.setattr(dynamorio, "elf_base", lambda _path: 0)
    assert dynamorio.instruction_data(profile, exe) == {}


def test_live_child_image(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    parent_dir, child_dir = tmp_path / "parent", tmp_path / "child"
    parent_dir.mkdir()
    child_dir.mkdir()
    child, _ = compile_fixture(child_dir, "bench_exec_fail")
    exe, benchmark = compile_fixture(parent_dir, "bench_exec_image")
    benchmark.args = (str(child),)
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    profile = exe.with_suffix(".dynamorio")
    rows = bench.instruction_rows(profile, exe)
    assert sum(row[2] for row in rows if row[0] == "known_work") == 4
    manifest = json.loads(profile.read_text())
    assert {part["image"] for part in manifest["profiles"]} == {str(exe), str(child)}
    benchmark.args = (str(child), "execveat")
    with pytest.raises(RuntimeError, match="successful execveat"):
        bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    assert not profile.exists()


def test_fatal_signal_not_cached(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_exec_image")
    source = tmp_path / "trap.ll"
    source.write_text(
        'target triple = "x86_64-unknown-linux-gnu"\n'
        "declare void @llvm.trap()\n"
        "define i32 @main() { call void @llvm.trap() unreachable }\n"
    )
    result = subprocess.run(
        [shutil.which("clang") or "clang", "-w", str(source), "-o", str(exe)],
        capture_output=True,
        text=True,
        env=bench.CLANG_ENV,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    with pytest.raises(RuntimeError, match="DynamoRIO exited"):
        bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    assert not exe.with_suffix(".dynamorio").exists()


def test_conditional_tail_calls(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    if not shutil.which("valgrind"):
        pytest.skip("comparison requires Callgrind")
    exe, benchmark = compile_fixture(tmp_path, "bench_tail")
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    bench.cached_callgrind(benchmark, exe, tmp_path / "state")
    dr = bench.instruction_rows(exe.with_suffix(".dynamorio"), exe)
    cg = bench.instruction_rows(exe.with_suffix(".callgrind"), exe)
    assert [r for r in dr if r[0] == "tail_dispatch"] == [
        r for r in cg if r[0] == "tail_dispatch"
    ]
    assert [
        (r[2], r[7], r[8]) for r in dr if r[0] == "tail_dispatch" and r[4] == "je"
    ] == [(2, 1, 1)]


def test_shared_thread_counters(tmp_path: Path, _tools: dynamorio.Tools) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_threads")
    bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    rows = bench.instruction_rows(exe.with_suffix(".dynamorio"), exe)
    branches = [
        row for row in rows if row[0] == "work" and asm_summary.is_conditional(row[4])
    ]
    assert sum(row[2] for row in branches) == 200000
    assert sum(row[7] or 0 for row in branches) == 199998
    assert sum(row[8] or 0 for row in branches) == 2


@pytest.mark.parametrize("args", [(), ("spawn",)])
def test_unvalidated_spawn_not_cached(
    tmp_path: Path, _tools: dynamorio.Tools, args: tuple[str, ...]
) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_spawn")
    benchmark.args = args
    with pytest.raises(RuntimeError, match="vfork/posix_spawn is unvalidated"):
        bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    assert not exe.with_suffix(".dynamorio").exists()
    assert not list((tmp_path / "state/data").glob("*/profile.dynamorio"))


@pytest.mark.parametrize("args", [(), ("child",)])
def test_redirected_popen_rejection(
    tmp_path: Path, _tools: dynamorio.Tools, args: tuple[str, ...]
) -> None:
    exe, benchmark = compile_fixture(tmp_path, "bench_popen")
    benchmark.args = args
    native = bench.run_with_input(benchmark, [str(exe), *args], True)
    assert native.returncode == 0, native.stderr
    parts = tmp_path / "segments"
    parts.mkdir()
    result = bench.run_with_input(
        benchmark,
        [
            str(_tools.runner),
            *dynamorio.OPTIONS,
            "-c",
            str(_tools.client),
            "--output",
            str(parts / "counts"),
            "--",
            str(exe),
            *args,
        ],
        True,
        env=bench.dynamorio_environment(benchmark, tmp_path / "config"),
    )
    assert result.stderr == ""
    assert result.returncode == (0 if args else 255)
    pattern = (
        r"vfork/posix_spawn is unvalidated.*pid=\d+ tid=\d+ "
        r"image=.*syscall=clone3?\(\d+\) flags=0x[0-9a-f]+"
    )
    with pytest.raises(RuntimeError, match=pattern):
        dynamorio.manifest(parts, exe, tmp_path / "manifest", _tools)
    assert not (tmp_path / "manifest").exists()
    with pytest.raises(RuntimeError, match=pattern):
        bench.cached_dynamorio(benchmark, exe, tmp_path / "state")
    assert not exe.with_suffix(".dynamorio").exists()
    assert not list((tmp_path / "state/data").glob("*/profile.dynamorio"))


def test_rejection_without_stderr_or_profiles(tmp_path: Path) -> None:
    # An abort need not execute the profile's exit callback. This protocol
    # check also runs on hosts where the live Nix/DR tests are unavailable.
    error = tmp_path / "counts.123.123.error"
    error.write_text(
        "instruction_counts: vfork/posix_spawn is unvalidated; "
        "pid=123 tid=123 image=/program syscall=clone(56) flags=0x4111\n"
    )
    with pytest.raises(RuntimeError, match=r"pid=123.*syscall=clone\(56\)"):
        dynamorio.check_rejections(tmp_path)
    error.write_text("")
    with pytest.raises(RuntimeError, match="empty rejection record"):
        dynamorio.check_rejections(tmp_path)
