"""The external-suite contract, exercised without C sources or llvm-test-suite."""

from __future__ import annotations

import json
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path
from unittest.mock import Mock

import pytest

from test.unit.test_bench import ROOT, bench


@pytest.fixture
def external(tmp_path: Path) -> Path:
    build = tmp_path / "suite"
    shutil.copytree(
        ROOT / "test/bench_external",
        build,
        ignore=shutil.ignore_patterns(".bench.lock", "Output"),
    )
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

    # The reason takes the place of `timed`; a suite older than that may
    # still say `timed = false`, but not both.
    def hello() -> bench.Benchmark:
        benchmarks, _ = bench.select_external([f"example={external}"], [], None)
        return next(b for b in benchmarks if b.name == "example/hello")

    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\nuntimed="test input"\n'
    )
    assert hello().untimed == "test input" and not hello().timed
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\ntimed=false\n'
    )
    assert hello().untimed == bench.LEGACY_UNTIMED
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\ntimed=false\nuntimed="short"\n'
    )
    with pytest.raises(SystemExit, match="timed and untimed together"):
        hello()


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


def test_explicit_exit_status_marker(
    external: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    (external / "hello.test").write_text(
        "# A self-checking program may print arbitrary diagnostics.\n"
        "VERIFY-EXIT-STATUS\n"
        "RUN: cd %S ; %S/hello\n"
    )
    benchmark = selected(external)
    assert not capsys.readouterr().err
    assert benchmark.exit_status_only and not benchmark.verify_commands
    assert bench.check_output(benchmark, "arbitrary\nexit 0\n", "different") is None
    assert bench.check_output(benchmark, "exit 2\n", None) == "exit status 2"
    assert bench.check_output(benchmark, "missing exit trailer\n", None) is not None


@pytest.mark.parametrize(
    "verification",
    [
        "VERIFY-EXIT-STATUS\nVERIFY-EXIT-STATUS\n",
        "VERIFY-EXIT-STATUS:\n",
        "VERIFY-EXIT-STATUS 0\n",
        "VERIFY-EXIT-STATUS\nVERIFY: diff %o %S/hello.reference_output\n",
    ],
)
def test_invalid_exit_status_marker(external: Path, verification: str) -> None:
    (external / "hello.test").write_text("RUN: cd %S ; %S/hello\n" + verification)
    with pytest.raises(SystemExit, match="VERIFY-EXIT-STATUS"):
        selected(external)


def test_inline_metadata_and_overrides(external: Path) -> None:
    test = external / "hello.test"
    test.write_text(
        'BENCH: timed = false\nBENCH: skipped = "explicit input"\n'
        "BENCH: profile_processes = true\nBENCH: layout_sensitive = false\n"
        'BENCH: code_size = "small"\nBENCH: target = "hello"\n' + test.read_text()
    )
    assert bench.select_external([str(external)], [], None) == ([], [])
    benchmarks, remaining = bench.select_external([str(external)], ["hello"], None)
    assert not remaining
    benchmark = benchmarks[0]
    assert not benchmark.timed and benchmark.skipped == "explicit input"
    assert benchmark.profile_processes and benchmark.layout_sensitive is False
    assert benchmark.code_size == "small"
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\ntimed=true\n'
    )
    benchmarks, _ = bench.select_external([str(external)], ["hello"], None)
    assert benchmarks[0].timed and benchmarks[0].skipped == "explicit input"


@pytest.mark.parametrize(
    "metadata",
    [
        "",
        "timed = nope",
        'timed = "false"',
        "timed = false\nBENCH: timed = true",
        "unknown = true",
        'path = "another.test"',
        'args = ["extra"]',
        'flags = ["-O2"]',
        'stdin = "input"',
        "suite_settings = true",
        "skipped = false",
        'code_size = "large"',
        'profile_processes = "true"',
        "layout_sensitive = 1",
        'target = "../hello"',
    ],
)
def test_invalid_inline_metadata(external: Path, metadata: str) -> None:
    test = external / "hello.test"
    test.write_text(f"BENCH: {metadata}\n" + test.read_text())
    # Valid overrides must not hide invalid declarations in the workload.
    (external / "bench.toml").write_text(
        '[[benchmark]]\npath="hello.test"\ntimed=true\n'
    )
    with pytest.raises(SystemExit):
        selected(external)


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


def test_cli_verification_modes(external: Path, tmp_path: Path) -> None:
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
        "llc",
        "--toolchain",
        "path",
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
    (external / "hello.test").write_text("RUN: cd %S ; %S/hello\nVERIFY-EXIT-STATUS\n")
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert "no VERIFY" not in result.stderr
    assert json.loads(report.read_text())["results"][0]["status"] == "ok"
    source = external / "hello.ll"
    source.write_text(source.read_text().replace("ret i32 0", "ret i32 3"))
    result = subprocess.run(command, capture_output=True, text=True)
    assert result.returncode != 0
    entry = json.loads(report.read_text())["results"][0]
    assert entry["status"] == "WRONG" and entry["detail"] == "exit status 3"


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


def test_external_flake_build_commands(
    external: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    call = Mock(
        return_value=subprocess.CompletedProcess([], 0, str(external) + "\n", "")
    )
    monkeypatch.setattr(bench, "run", call)
    assert bench.external_flake_builds([f"named={external}", f"{external}#custom"]) == [
        f"named={external}",
        str(external),
    ]
    first, second = [invocation.args[0] for invocation in call.call_args_list]
    assert first == [
        "nix",
        "--extra-experimental-features",
        "nix-command flakes",
        "build",
        "--no-link",
        "--print-out-paths",
        "--no-write-lock-file",
        "--no-update-lock-file",
        f"path:{external}#benchmark",
    ]
    assert second[-1] == f"path:{external}#custom"


@pytest.mark.parametrize(
    "error",
    [
        subprocess.CompletedProcess(
            [], 1, "", "noise\n" * 100 + "error: evaluation failed\n"
        ),
        FileNotFoundError("nix unavailable"),
        RuntimeError("timeout building the suite"),
    ],
)
def test_flake_build_failure_is_setup(
    external: Path,
    monkeypatch: pytest.MonkeyPatch,
    error: subprocess.CompletedProcess[str] | Exception,
) -> None:
    call = (
        Mock(side_effect=error)
        if isinstance(error, Exception)
        else Mock(return_value=error)
    )
    monkeypatch.setattr(bench, "run", call)
    with pytest.raises(SystemExit, match="SETUP external flake") as failure:
        bench.external_flake_builds([str(external)])
    message = str(failure.value)
    assert "Traceback" not in message and len(message.splitlines()) <= 21
    assert (
        str(error) if isinstance(error, Exception) else "evaluation failed"
    ) in message


def test_flake_requires_a_lock(external: Path) -> None:
    (external / "flake.lock").unlink()
    with pytest.raises(SystemExit, match=r"SETUP.*missing committed flake.lock"):
        bench.external_flake_builds([str(external)])


def test_readonly_joined_runtime(external: Path, tmp_path: Path) -> None:
    workload = tmp_path / "workload"
    workload.mkdir()
    for filename in ("hello.test", "hello.reference_output"):
        (external / filename).rename(workload / filename)
    (workload / "Output").mkdir()
    (workload / "Output/input").write_text("original\n")
    (external / "program").symlink_to("../workload", target_is_directory=True)
    (external / "build.ninja").write_text(
        "build program/hello: C_EXECUTABLE_LINKER__hello_Release\n"
        "  LINK_LIBRARIES = -lm\n"
    )
    readonly = [external, workload, *external.glob("*"), *workload.rglob("*")]
    for path in readonly:
        path.chmod(path.stat().st_mode & ~0o222)
    try:
        benchmark = selected(external)
        assert benchmark.setup is None and benchmark.setup_lock is None
        bench.prepare_benchmark(benchmark, tmp_path / "runtime", tmp_path / "state")
        assert benchmark.runtime_origin == str(external / "program")
        assert bench.check_output(benchmark, "hello\nexit 0\n", None) is None
        (benchmark.run_directory / "Output/input").write_text("changed\n")
        (benchmark.run_directory / "Output/new").write_text("new\n")
        assert (workload / "Output/input").read_text() == "original\n"
        assert not (workload / "Output/new").exists()
        assert not (external / ".bench.lock").exists()
    finally:
        for path in readonly:
            path.chmod(path.stat().st_mode | 0o200)


def test_external_flake_store_integration(tmp_path: Path) -> None:
    if not shutil.which("nix"):
        pytest.skip("Nix is unavailable")
    if sys.platform != "linux" or platform.machine() != "x86_64":
        pytest.skip("example flake targets x86_64-linux")
    source = ROOT / "test/bench_external"
    lock_hash = bench.file_hash(source / "flake.lock")
    report = tmp_path / "flake.json"
    environment = dict(os.environ)
    environment["NIX_CONFIG"] = environment.get("NIX_CONFIG", "") + (
        "\nconnect-timeout = 2\ndownload-attempts = 1\nstalled-download-timeout = 5\n"
    )
    result = subprocess.run(
        [
            sys.executable,
            str(ROOT / "scripts/bench.py"),
            "--external-flake",
            f"fixture={source}",
            "--state",
            str(tmp_path / "state"),
            "--suite",
            str(tmp_path / "no-llvm-suite"),
            "--no-run",
            "-c",
            "llc",
            "--toolchain",
            "path",
            "--march",
            "",
            "--json",
            str(report),
        ],
        capture_output=True,
        text=True,
        env=environment,
        timeout=120,
    )
    unavailable = (
        "could not resolve",
        "couldn't resolve",
        "network is unreachable",
        "unable to download",
        "cannot download",
        "failed to download",
        "cannot connect to socket",
        "connection refused",
        "connection timed out",
        "cannot fetch",
        "unable to open database",
        "error: interrupted by the user",
    )
    if result.returncode and any(word in result.stderr.lower() for word in unavailable):
        pytest.skip("Nix is unavailable/offline: " + result.stderr[-500:])
    assert result.returncode == 0, result.stderr
    entries = json.loads(report.read_text())["results"]
    assert [(entry["benchmark"], entry["status"]) for entry in entries] == [
        ("fixture/program/hello", "ok")
    ]
    assert bench.file_hash(source / "flake.lock") == lock_hash
    runtime = next((tmp_path / "state/work").glob("run-*/runtime/*/program"))
    (runtime / "Output/nested/input").write_text("private\n")
    (runtime / "Output/new").write_text("private\n")
    references = list(runtime.parent.glob("references/*/hello.reference_output"))
    assert len(references) == 1 and not references[0].is_relative_to(runtime)


def test_workload_environment_survives_private_copies_and_execution(
    external: Path, tmp_path: Path
) -> None:
    test = external / "hello.test"
    test.write_text(
        'BENCH: environment = { PYTHONHASHSEED = "0", LLPARSE_DATA = "%S/data" }\n'
        "RUN: cd %S ; %S/hello\n"
        "VERIFY-EXIT-STATUS\n"
    )
    (external / "data").mkdir()
    first = selected(external)
    state = tmp_path / "state"
    bench.prepare_benchmark(first, tmp_path / "first", state)
    assert dict(first.environment)["LLPARSE_DATA"] == str(first.run_directory / "data")
    first.args = (
        "-c",
        "import os; print(os.environ['PYTHONHASHSEED']); "
        "print(os.environ['LLPARSE_DATA'])",
    )
    expected = f"0\n{first.run_directory / 'data'}\n"
    assert bench.execute(first, Path(sys.executable)) == expected + "exit 0\n"
    assert (
        bench.run_with_input(first, [sys.executable, *first.args], capture=True).stdout
        == expected
    )
    # Cache identities use the suite path, never a particular private copy.
    exe = tmp_path / "exe"
    exe.write_bytes(b"dummy executable")
    first.args = ()
    key = bench.runtime_key(first, exe, state)
    second = selected(external)
    bench.prepare_benchmark(second, tmp_path / "second", state)
    assert bench.runtime_key(second, exe, state) == key
    second.environment = tuple(
        (name, "1" if name == "PYTHONHASHSEED" else value)
        for name, value in second.environment
    )
    assert bench.runtime_key(second, exe, state) != key


@pytest.mark.parametrize(
    "value",
    [None, "PYTHONHASHSEED=0", {"PYTHONHASHSEED": 0}, {"bad=name": "x"}, {"A": "\0"}],
)
def test_invalid_workload_environment(value: object) -> None:
    with pytest.raises(SystemExit, match="environment is a table"):
        bench.entry_environment({"environment": value})


def test_pgo_train_names_a_training_workload(external: Path, tmp_path: Path) -> None:
    """BENCH: pgo_train names a .test beside the workload that runs the same
    executable; auto trains on it, same on the measured input, and the
    workloads naming it train once."""
    hello = (external / "hello.test").read_text()
    (external / "train.test").write_text('BENCH: skipped = "PGO training"\n' + hello)
    (external / "hello.test").write_text('BENCH: pgo_train = "train.test"\n' + hello)
    (external / "again.test").write_text('BENCH: pgo_train = "train.test"\n' + hello)
    benchmarks, _ = bench.select_external([f"example={external}"], [], None)
    measured = {b.name: b for b in benchmarks}
    benchmark = measured["example/hello"]
    assert benchmark.pgo_train == "auto"
    assert benchmark.pgo_train_tests == (external / "train.test",)
    state = tmp_path / "state"
    state.mkdir()
    runs, kind = bench.pgo_external_training(
        benchmark, "auto", state, tmp_path / "runtime"
    )
    assert kind == "workload" and [t.name for t, _ in runs] == ["example/train"]
    train = runs[0][0]
    assert train.units == benchmark.units
    assert train.run_directory.is_relative_to(tmp_path / "runtime")
    runs, kind = bench.pgo_external_training(
        benchmark, "same", state, tmp_path / "runtime-same"
    )
    assert kind == "same" and [t.name for t, _ in runs] == [benchmark.name]
    with pytest.raises(RuntimeError, match="SMALL_PROBLEM_SIZE"):
        bench.pgo_external_training(benchmark, "small", state, tmp_path / "r")
    again = measured["example/again"]
    identity = bench.pgo_training_identity(benchmark, None)
    assert bench.pgo_training_identity(again, None) == identity
    assert bench.pgo_training_identity(again, "same") != identity
    assert bench.pgo_refusal([benchmark], []) is None


def test_pgo_train_may_name_several_workloads(external: Path, tmp_path: Path) -> None:
    """A list of training workloads trains on each; one that names itself
    among them, as SPEC's train inputs do, is flagged as trained on its
    measured input."""
    hello = (external / "hello.test").read_text()
    names = '["hello.test", "other.test"]'
    (external / "other.test").write_text(hello)
    (external / "hello.test").write_text(f"BENCH: pgo_train = {names}\n" + hello)
    benchmark = selected(external)
    assert [p.name for p in benchmark.pgo_train_tests] == ["hello.test", "other.test"]
    state = tmp_path / "state"
    state.mkdir()
    runs, kind = bench.pgo_external_training(
        benchmark, "auto", state, tmp_path / "runtime"
    )
    assert kind == "workload"
    assert [t.name for t, _ in runs] == ["example/hello", "example/other"]
    directories = {t.run_directory for t, _ in runs}
    assert len(directories) == 2
    profile = bench.PgoProfile(
        tmp_path / "p", "aa", "workload", {}, ("example/hello", "example/other")
    )
    record = bench.pgo_json("train", {"example/hello": profile}, {})
    program = record["programs"]["example/hello"]
    assert program["train_equals_measure"]
    assert program["train_workloads"] == ["example/hello", "example/other"]
    key = bench.pgo_profile_key(benchmark, [t for t, _ in runs], kind, {})
    assert len(key["runs"]) == 2 and "args" not in key
    # A workload may name itself alone, as SPEC's one train input does.
    (external / "hello.test").write_text('BENCH: pgo_train = ["hello.test"]\n' + hello)
    alone = selected(external)
    assert alone.pgo_train_tests == (external / "hello.test",)


def _training_suite(external: Path, run: str, environment: str) -> bench.Benchmark:
    """hello.test trained by train.test, which runs in %S/train with `run`
    as its arguments and `environment` as its BENCH environment, as
    CPython's training workload does."""
    (external / "train").mkdir()
    (external / "train/script.py").write_text("pass\n")
    (external / "train.test").write_text(
        'BENCH: skipped = "training workload"\n'
        f"BENCH: environment = {{ {environment} }}\n"
        f"RUN: cd %S/train ; %S/hello {run}\n"
        "VERIFY-EXIT-STATUS\n"
    )
    hello = external / "hello.test"
    hello.write_text('BENCH: pgo_train = "train.test"\n' + hello.read_text())
    return selected(external)


def _training_run(benchmark: bench.Benchmark, run: Path) -> tuple[bench.Benchmark, str]:
    """The training run of `benchmark` set up in the private runtime copy
    of the run directory `run`, and what it trains on."""
    state = run / "state"
    state.mkdir(parents=True)
    trains, kind = bench.pgo_external_training(
        benchmark, "auto", state, run / "runtime"
    )
    return trains[0][0], kind


def _main_run_fields(train: bench.Benchmark) -> dict[str, object]:
    """`pgo_run_fields()` as main had it before it named the origin of a
    private runtime copy: the arguments and environment as they run."""
    return {
        "args": train.args,
        "stdin": bench.hashlib.sha256(
            bench._input_text(train).encode("utf-8", errors="surrogateescape")
        ).hexdigest(),
        "directory": Path(train.runtime_origin or train.run_directory).name,
        "files": train.runtime_files,
        "environment_sha256": bench.digest(bench.execution_environment(train)),
    }


def test_pgo_profile_key_names_the_runtime_origin(
    external: Path, tmp_path: Path
) -> None:
    """Two training setups of one workload, in the private runtime copies of
    two runs, train under one profile key: the paths into the copy, in the
    arguments and in the environment, are named by the directory copied.
    The training runs themselves still read their own copies."""
    benchmark = _training_suite(
        external,
        "-S -B %S/train/script.py --input=%S/train/script.py",
        'PYTHONHOME="%S/home", PYTHONPATH="%S/train"',
    )
    origin = str(external / "train")
    keys, trains = [], []
    for run in ("run-_7nzsqb_", "run-niu9ftjo"):
        train, kind = _training_run(benchmark, tmp_path / run)
        private = str(train.run_directory)
        assert run in private and train.runtime_origin == origin
        assert train.args == (
            "-S",
            "-B",
            private + "/script.py",
            "--input=" + private + "/script.py",
        )
        assert dict(train.environment) == {
            "PYTHONHOME": str(external / "home"),
            "PYTHONPATH": private,
        }
        trains.append(train)
        keys.append(bench.pgo_profile_key(benchmark, [train], kind, {}))
    # Main's key differed between the two; now it is one.
    assert _main_run_fields(trains[0]) != _main_run_fields(trains[1])
    assert keys[0] == keys[1]
    assert keys[0]["args"] == (
        "-S",
        "-B",
        origin + "/script.py",
        "--input=" + origin + "/script.py",
    )
    environment = {**bench.execution_environment(trains[0]), "PYTHONPATH": origin}
    assert keys[0]["environment_sha256"] == bench.digest(environment)


def test_pgo_run_fields_without_private_paths_keep_their_key(
    external: Path, tmp_path: Path
) -> None:
    """A training run whose arguments and environment name nothing inside
    its private copy has the fields it had before, so that the profiles
    cached under them keep hitting: here options, a path into the build
    outside the run directory and a home outside it."""
    benchmark = _training_suite(
        external, "-n 3 --level=fast %S/hello.ll", 'PYTHONHOME="%S/home"'
    )
    train, _ = _training_run(benchmark, tmp_path / "run-a")
    assert train.runtime_origin == str(external / "train")
    assert train.args == ("-n", "3", "--level=fast", str(external / "hello.ll"))
    assert bench.pgo_run_fields(train) == _main_run_fields(train)
    # A program without a private external copy keeps main's fields too.
    plain = bench.Benchmark(
        "SingleSource/x", tmp_path / "x.c", args=("-x", str(tmp_path / "in"))
    )
    assert bench.pgo_run_fields(plain) == _main_run_fields(plain)


@pytest.mark.parametrize(
    "value",
    [
        '"missing.test"',
        '["hello.test", "hello.test"]',
        '"../hello.test"',
        "3",
        '"small"',
        "[]",
    ],
)
def test_pgo_train_of_external_workloads_is_checked(external: Path, value: str) -> None:
    hello = external / "hello.test"
    hello.write_text(f"BENCH: pgo_train = {value}\n" + hello.read_text())
    with pytest.raises(SystemExit, match="pgo_train"):
        selected(external)


def test_lto_and_pgo_refuse_units_they_cannot_build(tmp_path: Path) -> None:
    """An assembly unit cannot become bitcode or be instrumented: the
    program reports why instead of dropping the unit."""
    units = (bench.Unit(tmp_path / "a.c"), bench.Unit(tmp_path / "fast.S"))
    benchmark = bench.Benchmark(
        "s/w", tmp_path, multi_units=units, external_build=tmp_path
    )
    reason = bench.external_variant_ir(benchmark, tmp_path, "", "thin", None)
    assert reason == "--lto thin needs C or C++ units, not fast.S"
    trained = bench.pgo_profile(
        benchmark,
        choice=None,
        suite=tmp_path,
        state=tmp_path / "state",
        work=tmp_path / "work",
        march="",
    )
    assert trained == "PGO training: --pgo needs C or C++ units, not fast.S"
    benchmark.multi_units = units[:1]
    assert bench.whole_program_refusal(benchmark, "--pgo") is None
