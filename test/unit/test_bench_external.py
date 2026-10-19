"""The external-suite contract, exercised without C sources or llvm-test-suite."""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from test.unit.test_bench import ROOT, bench


@pytest.fixture
def external(tmp_path: Path) -> Path:
    build = tmp_path / "suite"
    shutil.copytree(ROOT / "test/bench_external", build)
    return build


def selected(build: Path) -> bench.Benchmark:
    benchmarks, remaining = bench.select_external([f"example={build}"], [], None)
    assert not remaining
    return benchmarks[0]


def test_defaults_and_unique_names(external: Path, tmp_path: Path) -> None:
    other = tmp_path / "other" / "suite"
    shutil.copytree(external, other)
    benchmarks, remaining = bench.select_external([str(external), str(other)], [], None)
    assert len(benchmarks) == 2 and not remaining
    assert benchmarks[0].name != benchmarks[1].name
    assert bench.benchmark_directory(benchmarks[0]) != bench.benchmark_directory(
        benchmarks[1]
    )
    first = benchmarks[0]
    assert first.timed and first.layout_sensitive is None
    assert first.code_size == "medium" and not first.profile_processes
    assert first.args == () and first.setup is None
    with pytest.raises(SystemExit, match="duplicate external suite name"):
        bench.select_external([f"same={external}", f"same={other}"], [], None)
    first.name = "a/b_c"
    benchmarks[1].name = "a_b/c"
    assert bench.benchmark_directory(first) != bench.benchmark_directory(benchmarks[1])


def test_optional_toml(external: Path) -> None:
    (external / "another.test").write_text((external / "hello.test").read_text())
    (external / "bench.toml").write_text("""
[[benchmark]]
path = "hello.test"
timed = false
layout_sensitive = false
profile_processes = true
code_size = "small"
[[benchmark]]
path = "another.test"
skipped = "long workload"
""")
    benchmark = selected(external)
    assert benchmark.name == "example/hello"
    assert not benchmark.timed and benchmark.layout_sensitive is False
    assert benchmark.profile_processes and benchmark.code_size == "small"
    explicit, remaining = bench.select_external(
        [f"example={external}"], ["another"], None
    )
    assert len(explicit) == 1 and explicit[0].skipped == "long workload"
    assert not remaining
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\nunknown=true\n'
    )
    with pytest.raises(SystemExit, match="unknown keys unknown"):
        selected(external)
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\ntimed="no"\n'
    )
    with pytest.raises(SystemExit, match="timed is true or false"):
        selected(external)


def test_missing_reference_is_setup_error(external: Path, tmp_path: Path) -> None:
    (external / "hello.reference_output").unlink()
    with pytest.raises(RuntimeError, match="missing benchmark reference"):
        bench.prepare_benchmark(
            selected(external), tmp_path / "runtime", tmp_path / "state"
        )


def test_diff_verification(external: Path) -> None:
    benchmark = selected(external)
    assert bench.check_output(benchmark, "hello\r\nexit 0\n", None) is None
    assert bench.check_output(benchmark, "wrong\nexit 0\n", None).startswith(
        "VERIFY diff:"
    )
    assert bench.check_output(benchmark, "hello\nexit 2\n", None) == "exit status 2"
    assert (
        bench.check_output(benchmark, "wrong\nexit 0\n", "wrong\nexit 0\n") is not None
    )


def test_missing_verify_warns_and_requires_exit_zero(
    external: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    (external / "hello.test").write_text("RUN: cd %S ; %S/hello\n")
    benchmark = selected(external)
    assert "no VERIFY; checking exit status 0 only" in capsys.readouterr().err
    assert benchmark.exit_status_only
    assert bench.check_output(benchmark, "no newlineexit 0\n", None) is None
    assert bench.check_output(benchmark, "exit 1\n", None) == "exit status 1"


@pytest.mark.parametrize(
    "line",
    [
        "VERIFY: echo anything",
        "VERIFY: diff --ignore-all-space REF %o",
        "VERIFY: zstd -d -f -q -o %t REF.zst",
        "VERIFY: diff %t %o",
        "RUN: cd %S ; %S/hello > output",
        "RUN: cd %S/../outside ; %S/hello",
    ],
)
def test_invalid_test_rejected(external: Path, line: str) -> None:
    text = "RUN: cd %S ; %S/hello\n" if line.startswith("VERIFY:") else ""
    (external / "hello.test").write_text(text + line + "\n")
    with pytest.raises(SystemExit):
        selected(external)


def test_subdirectory_and_decompressed_reference(
    external: Path, tmp_path: Path
) -> None:
    if not (zstd := shutil.which("zstd")):
        pytest.skip("zstd unavailable")
    data = tmp_path / "original"
    data.mkdir()
    (data / "input").write_text("hello\n")
    runtime = external / "work"
    runtime.mkdir()
    (runtime / "files").symlink_to(data, target_is_directory=True)
    compressed = tmp_path / "reference.zst"
    subprocess.run([zstd, "-q", "-o", str(compressed), str(data / "input")], check=True)
    (external / "hello.test").write_text(
        "RUN: cd %S/work ; %S/hello 'two words' < %S/work/files/input\n"
        f"VERIFY: zstd -d -f -q -o %t {compressed}\n"
        "VERIFY: diff %t %S/work/result\n"
    )
    benchmark = selected(external)
    bench.prepare_benchmark(benchmark, tmp_path / "runtime", tmp_path / "state")
    assert benchmark.args == ("two words",)
    assert benchmark.stdin == benchmark.run_directory / "files/input"
    assert not (benchmark.run_directory / "files").is_symlink()
    compressed.unlink()  # Reference was snapshotted too.
    (benchmark.run_directory / "result").write_text("hello\n")
    assert bench.check_output(benchmark, "exit 0\n", None) is None
    (benchmark.run_directory / "result").write_text("wrong\n")
    assert bench.check_output(benchmark, "exit 0\n", None) is not None
    assert not (runtime / "result").exists()


def test_nix_compile_commands(external: Path) -> None:
    commands = [
        {
            "directory": str(external),
            "file": "hello.ll",
            "command": "/nix/store/fake-clang-wrapper/bin/clang -O2 "
            "-I/nix/store/headers/include "
            "-isystem /nix/store/system/include -D NAME=1 -c hello.ll "
            "-o CMakeFiles/hello.dir/hello.ll.o",
        }
    ]
    (external / "compile_commands.json").write_text(json.dumps(commands))
    benchmark = selected(external)
    assert benchmark.units[0].source == external / "hello.ll"
    assert benchmark.units[0].flags == (
        "-I/nix/store/headers/include",
        "-isystem",
        "/nix/store/system/include",
        "-D",
        "NAME=1",
    )


def test_ir_shared_and_source_changes_invalidate(
    external: Path, tmp_path: Path
) -> None:
    (external / "another.test").write_text((external / "hello.test").read_text())
    benchmarks, _ = bench.select_external([f"example={external}"], [], None)
    state = tmp_path / "state"
    first = bench.prepare_ir(benchmarks, tmp_path / "no-llvm-suite", state, "", 2)
    assert first["example/another"] == first["example/hello"]
    assert isinstance(first["example/hello"], list)
    source = external / "hello.ll"
    source.write_text(source.read_text().replace("hello", "world"))
    second = bench.prepare_ir(benchmarks, tmp_path / "no-llvm-suite", state, "", 2)
    assert second["example/hello"] != first["example/hello"]


def test_cli_wrong_and_ok(external: Path, tmp_path: Path) -> None:
    report = tmp_path / "report.json"
    command = [
        sys.executable,
        str(ROOT / "scripts/bench.py"),
        "--external",
        f"example={external}",
        "--state",
        str(tmp_path / "state"),
        "--no-run",
        "-c",
        "clang",
        "--march",
        "",
        "--suite",
        str(tmp_path / "nonexistent"),
        "--json",
        str(report),
    ]
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert json.loads(report.read_text())["results"][0]["status"] == "ok"
    (external / "hello.reference_output").write_text("wrong\n")
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode != 0
    assert json.loads(report.read_text())["results"][0]["status"] == "WRONG"
    (external / "hello.reference_output").unlink()
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode != 0
    entry = json.loads(report.read_text())["results"][0]
    assert (
        entry["status"] == "SETUP" and "missing benchmark reference" in entry["detail"]
    )


def test_runtime_keys_follow_data_but_not_private_paths(
    external: Path, tmp_path: Path
) -> None:
    (external / "hello.test").write_text(
        "RUN: cd %S ; %S/hello --input=%S/data\n"
        "VERIFY: diff %o %S/hello.reference_output\n"
    )
    data = tmp_path / "data"
    data.write_text("one\n")
    (external / "data").symlink_to(data)
    exe = tmp_path / "exe"
    exe.write_bytes(b"dummy executable for hashing")
    state = tmp_path / "state"
    first = selected(external)
    bench.prepare_benchmark(first, tmp_path / "first", state)
    key = bench.runtime_key(first, exe, state)
    second = selected(external)
    bench.prepare_benchmark(second, tmp_path / "second", state)
    assert bench.runtime_key(second, exe, state) == key
    (first.run_directory / "data").write_text("generated output\n")
    assert bench.runtime_key(first, exe, state) == key
    assert data.read_text() == "one\n"
    data.write_text("two\n")
    third = selected(external)
    bench.prepare_benchmark(third, tmp_path / "third", state)
    assert bench.runtime_key(third, exe, state) != key
    other = tmp_path / "other" / "suite"
    shutil.copytree(external, other)
    fourth = selected(other)
    bench.prepare_benchmark(fourth, tmp_path / "fourth", state)
    assert bench.runtime_key(fourth, exe, state) != bench.runtime_key(third, exe, state)


def test_fpcmp_path_comes_from_build(external: Path) -> None:
    (external / "hello.test").write_text(
        "RUN: cd %S ; %S/hello\n"
        "VERIFY: %b/fpcmp-target -r 0.01 -a 0.1 %o %S/hello.reference_output\n"
    )
    benchmark = selected(external)
    assert benchmark.verify_commands[0][0] == str(external / "tools/fpcmp-target")
    assert benchmark.verify_commands[0][1:5] == ("-r", "0.01", "-a", "0.1")


def test_runtime_cannot_overwrite_the_reference(external: Path, tmp_path: Path) -> None:
    benchmark = selected(external)
    bench.prepare_benchmark(benchmark, tmp_path / "runtime", tmp_path / "state")
    (benchmark.run_directory / "hello.reference_output").write_text("wrong\n")
    assert bench.check_output(benchmark, "wrong\nexit 0\n", None) is not None
    assert bench.check_output(benchmark, "hello\nexit 0\n", None) is None


def test_cmake_runtime_output_directory(external: Path) -> None:
    output = external / "bin"
    output.mkdir()
    (external / "hello.test").rename(output / "hello.test")
    (external / "hello.reference_output").rename(output / "hello.reference_output")
    benchmark = selected(external)
    assert benchmark.name == "example/bin/hello"
    assert benchmark.units[0].source == external / "hello.ll"
    assert benchmark.run_directory == output
