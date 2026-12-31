from __future__ import annotations

import ast
import fcntl
import functools
import importlib.util
import json
import os
import platform
import re
import resource
import shlex
import shutil
import subprocess
import sys
import threading
from argparse import Namespace
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from subprocess import CompletedProcess
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]


def _bench() -> ModuleType:
    spec = importlib.util.spec_from_file_location(
        "bench", ROOT / "scripts" / "bench.py"
    )
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["bench"] = module
    spec.loader.exec_module(module)
    return module


bench = _bench()


@pytest.fixture(autouse=True)
def _quiet_machine(monkeypatch: pytest.MonkeyPatch) -> None:
    """Perf samples are reused only if taken on a quiet machine; the tests
    say how loaded it is."""
    monkeypatch.setattr(bench, "load_average", lambda: 0.5)


# The real lookup, for the test of the check itself.
HOST_TOOL = bench.host_tool


def any_host_tool(tool: str) -> str:
    return f"/host/bin/{tool}"


@pytest.fixture(autouse=True)
def _host_tools(monkeypatch: pytest.MonkeyPatch) -> None:
    """bench.main() checks that the host has perf, taskset, prlimit and the
    other tools the run needs; the tests run on hosts with or without
    them."""
    monkeypatch.setattr(bench, "host_tool", any_host_tool)


@pytest.fixture(autouse=True)
def _toolchain_on_path(monkeypatch: pytest.MonkeyPatch) -> None:
    """bench.main() would build the pinned toolchain with Nix; these tests use
    the compilers on PATH (test/unit/test_toolchain.py tests the selection)."""
    monkeypatch.setattr(bench, "configure_toolchain", lambda *_: None)


@pytest.fixture(autouse=True)
def _shell_path(monkeypatch: pytest.MonkeyPatch) -> None:
    """bench.main() would build the flake's bench-path with Nix and run
    everything with it; these tests keep the shell's PATH
    (test/unit/test_toolchain.py tests the flake's)."""
    monkeypatch.setattr(bench, "configure_path", lambda *_, **__: None)


def test_padding_goes_in_front_of_all_code(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_bytes(b"\t.text\n\t.globl\tf\nf:\n\t# \xff\rend\n\tretq\n")
    assert bench.padded(asm, 0) == asm
    text = bench.padded(asm, 8).read_bytes()
    assert text.index(b".skip\t8, 0xcc") < text.index(b"f:")
    assert b"# \xff\rend\n" in text


def test_padding_moves_hot_functions(tmp_path: Path) -> None:
    """The linker puts `.text.hot.` in front of `.text`."""
    asm = tmp_path / "a.s"
    asm.write_text("\t.text\nf:\n")
    other = tmp_path / "b.s"
    other.write_text('\t.section\t.text.hot.,"ax",@progbits\ng:\n')
    assert bench.has_hot_section([asm, other])
    assert not bench.has_hot_section([asm])
    assert bench.padded(asm, 8, hot=True).read_text() == (
        '\t.section\t.text.hot.,"ax",@progbits\n\t.skip\t8, 0xcc\n\t.text\nf:\n'
    )


def test_padding_without_a_text_directive(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_text("f:\n\tretq\n")
    text = bench.padded(asm, 4).read_text()
    assert text.startswith("\t.text\n\t.skip\t4, 0xcc\n")


def test_perf_csv_is_read_by_event() -> None:
    output = (
        "3591234567,,cpu_core/cycles/u,1000,100.00,,\n"
        "<not counted>,,cpu_atom/cycles/u,0,0.00,,\n"
        "7100000,,cpu_core/branch-misses/u,1000,100.00,,\n"
    )
    events = ("cycles", "branch-misses")
    names = ["cpu_core/cycles/u", "cpu_core/branch-misses/u"]
    assert bench.parse_perf(output, events, names) == {
        "cycles": 3591234567.0,
        "branch-misses": 7100000.0,
    }


def test_perf_counts_apart_from_program_stderr(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # PolyBench dumps its arrays to stderr without a final newline.
    def run(
        _benchmark: bench.Benchmark, command: list[str], **_options: object
    ) -> subprocess.CompletedProcess[str]:
        out = Path(command[command.index("-o") + 1])
        out.write_text(
            "3591234567,,cpu_core/cycles/u,1000,100.00,,\n"
            "7100000,,cpu_core/branch-misses/u,1000,100.00,,\n",
            encoding="utf-8",
        )
        return subprocess.CompletedProcess(command, 0, "", "0.25 0.5 0.75")

    monkeypatch.setattr(bench, "run_with_input", run)
    benchmark = bench.Benchmark("input", tmp_path / "x.ll")
    [(runs, _, known)] = bench.perf_stat(
        benchmark, [tmp_path / "x"], ("cycles", "branch-misses"), "cpu_core", None, 2
    )
    assert not known  # Unpinned: another thread of its core may have run.
    assert runs == [{"cycles": 3591234567.0, "branch-misses": 7100000.0}] * 2


def test_perf_runs_interleaved(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    # The executables take turns run by run, so that a slow phase of the
    # machine falls on all of them alike.
    order: list[str] = []

    def run(
        _benchmark: bench.Benchmark, command: list[str], **_options: object
    ) -> subprocess.CompletedProcess[str]:
        exe = next(part for part in command if part.startswith(str(tmp_path)))
        order.append(Path(exe).name)
        out = Path(command[command.index("-o") + 1])
        out.write_text(f"{len(order)},,cycles:u,1000,100.00,,\n", encoding="utf-8")
        return subprocess.CompletedProcess(command, 0, "", "")

    monkeypatch.setattr(bench, "run_with_input", run)
    benchmark = bench.Benchmark("input", tmp_path / "x.ll")
    exes = [tmp_path / "main", tmp_path / "fp"]
    results = bench.perf_stat(benchmark, exes, ("cycles",), "", None, 3)
    assert order == ["main", "fp"] * 3
    assert [[run["cycles"] for run in runs] for runs, _, _ in results] == [
        [1.0, 3.0, 5.0],
        [2.0, 4.0, 6.0],
    ]


def test_static_counts(tmp_path: Path) -> None:
    asm = tmp_path / "x.s"
    asm.write_text(
        "f:\n\tmovq\t%rbx, 8(%rsp)\n\tjmp\t.L1\n.L1:\n\t.p2align\t4\n\tretq\n"
    )
    assert bench.static_counts([asm]) == {"insts": 3, "jmp": 1, "rsp": 1}
    # Over the translation units of a program together.
    assert bench.static_counts([asm, asm]) == {"insts": 6, "jmp": 2, "rsp": 2}


def _suite(tmp_path: Path) -> Path:
    for name in ("Shootout/sieve.c", "BenchmarkGame/nsieve-bits.c", "Shootout/fib2.c"):
        path = tmp_path / "SingleSource" / "Benchmarks" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("int main(void) { return 0; }\n")
    reference = (
        tmp_path / "SingleSource" / "Benchmarks" / "Shootout/fib2.reference_output"
    )
    reference.write_text("0\nexit 0\n")
    return tmp_path


LISTING = """
# comment
[[benchmark]]
path = "Shootout/sieve.c"

[[benchmark]]
path = "BenchmarkGame/nsieve-bits.c"

[[benchmark]]
path = "Shootout/fib2.c"
flags = ["-DX"]

[[benchmark]]
path = "Shootout/fib2.c"
args = ["30"]
untimed = "too short"

[[benchmark]]
path = "Shootout/sieve.c"
stdin = { numbers = 3 }
"""


def test_untimed_takes_a_reason(tmp_path: Path) -> None:
    """An entry is timed unless it says why not; the old marker without a
    reason is an error that names its replacement."""
    suite = _suite(tmp_path)
    assert bench.suite_benchmark(suite, "Shootout/fib2.c", {}).timed
    explicit = bench.suite_benchmark(suite, "Shootout/fib2.c", {"untimed": False})
    assert explicit.timed and explicit.untimed is None
    for entry, message in (
        ({"timed": False}, 'timed is gone; give the reason, untimed = "why"'),
        ({"timed": True}, "timed is gone"),
        ({"untimed": True}, "untimed is the reason, a string"),
        ({"untimed": " "}, "untimed is the reason, a string"),
    ):
        with pytest.raises(SystemExit, match=message):
            bench.suite_benchmark(suite, "Shootout/fib2.c", entry)


def test_untimed_programs_are_described() -> None:
    """A run that asked for timing says why programs have none: by name
    where a reason has few, else how many."""
    source = Path("unused.ll")
    benchmarks = [
        bench.Benchmark("timed", source),
        bench.Benchmark("short", source, untimed="too short"),
        *(bench.Benchmark(f"new{n}", source, untimed="not measured") for n in range(5)),
    ]
    assert bench.describe_untimed(benchmarks) == [
        "not timed: short: too short",
        "not timed: 5 programs: not measured",
    ]


def test_spread_notes_are_printed_for_timed_programs(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    noted = bench.suite_benchmark(
        suite, "Shootout/fib2.c", {"spread": "2%: waits for memory"}
    )
    assert noted.timed and noted.spread == "2%: waits for memory"
    quiet = bench.Benchmark("quiet", Path("unused.ll"))
    off = bench.Benchmark("off", Path("unused.ll"), untimed="short", spread="any")
    assert bench.describe_spread([quiet, noted, off]) == [
        "spread between runs: Shootout/fib2: 2%: waits for memory"
    ]
    with pytest.raises(SystemExit, match="spread is a note, a string"):
        bench.suite_benchmark(suite, "Shootout/fib2.c", {"spread": True})


def test_catalog_entries_say_why_they_are_untimed() -> None:
    entries = bench.benchmark_entries(None)
    assert entries and not any("timed" in entry for entry in entries)
    reasons = [entry["untimed"] for entry in entries if "untimed" in entry]
    assert reasons and all(isinstance(r, str) and r.strip() for r in reasons)


def test_names_select_benchmarks(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(LISTING)
    names = [b.name for b in bench.select([], suite, listing)]
    assert names == [
        "Shootout/sieve",
        "BenchmarkGame/nsieve-bits",
        "Shootout/fib2",
        "Shootout/fib2@30",
        "Shootout/sieve@stdin3",
    ]
    # A whole last component wins over part of another name.
    assert [b.name for b in bench.select(["sieve"], suite, listing)] == [
        "Shootout/sieve"
    ]
    (fib2,) = bench.select(["fib2"], suite, listing)
    (fib2_30,) = bench.select(["fib2@30"], suite, listing)
    assert fib2.flags == ("-DX",)
    assert fib2.reference is not None and fib2.stdin is None and fib2.timed
    # Other arguments than the suite's own have no reference output.
    assert fib2_30.args == ("30",) and fib2_30.reference is None
    assert not fib2_30.timed and fib2_30.untimed == "too short"
    # The name a report shows selects the same program.
    (shown,) = bench.select(
        ["SingleSource/Benchmarks/Shootout/fib2@30"], suite, listing
    )
    assert shown == fib2_30
    with pytest.raises(SystemExit):
        bench.select(["nothing"], suite, listing)


def test_generated_input() -> None:
    assert bench.numbers_text(3) == "-300\n-293\n-286\n"


def test_unknown_keys_are_rejected(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text('[[benchmark]]\npath = "Shootout/fib2.c"\nargz = ["1"]\n')
    with pytest.raises(SystemExit, match="argz"):
        bench.select([], suite, listing)


def test_local_ll_takes_arguments(tmp_path: Path) -> None:
    ll = tmp_path / "q.ll"
    ll.write_text("")
    (benchmark,) = bench.select([f"{ll}:13 x"], tmp_path)
    assert benchmark.is_ll and benchmark.args == ("13", "x")


def test_configurations() -> None:
    assert bench.parse_config("llc").label == "llc"
    config = bench.parse_config(f"mine=llpc:{ROOT}")
    assert (config.label, config.kind, config.root) == ("mine", "llpc", ROOT)
    config = bench.parse_config("o2=gcc@-O2")
    assert (config.label, config.kind, config.args) == ("o2", "gcc", ("-O2",))
    with pytest.raises(SystemExit):
        bench.parse_config("gcc:/tmp")
    with pytest.raises(SystemExit):
        bench.parse_config("llc:/tmp")
    config = bench.parse_config("llpc@--regalloc-experiment=x@--no-cmov-conversion")
    assert (config.label, config.kind, config.args) == (
        "llpc",
        "llpc",
        ("--regalloc-experiment=x", "--no-cmov-conversion"),
    )
    config = bench.parse_config(f"exp=llpc:{ROOT}@--no-cmov-conversion")
    assert (config.label, config.root, config.args) == (
        "exp",
        ROOT,
        ("--no-cmov-conversion",),
    )
    with pytest.raises(SystemExit):
        bench.parse_config("llc@-O3")
    # clang -O3 optimized the optimized IR again; it is no configuration.
    with pytest.raises(SystemExit, match="use llpc, llpc:PATH, llc or gcc"):
        bench.parse_config("clang")
    with pytest.raises(SystemExit, match="use llpc, llpc:PATH, llc or gcc"):
        bench.parse_config("base=clang")


def test_llc_compiles_at_o3(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    commands: list[list[str]] = []
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "llc 23"})
    monkeypatch.setattr(
        bench,
        "run",
        lambda command, **_options: (
            commands.append(command) or subprocess.CompletedProcess(command, 0, "", "")
        ),
    )
    ll = tmp_path / "p.ll"
    ll.write_text("")
    config = bench.parse_config("llc")
    # The flags are part of the key: assembly of llc -O2 is not reused.
    assert bench.assembly_key(config, ll)["flags"] == ["-O3", "-relocation-model=pic"]
    bench.compile_assembly(config, ll, tmp_path / "p.s")
    assert commands == [
        ["llc", "-O3", "-relocation-model=pic", "-o", str(tmp_path / "p.s"), str(ll)]
    ]


@pytest.mark.parametrize(("load", "factor"), [(1.0, 2.0), (48.0, 3.0), (160.0, 8.0)])
def test_local_llpc_compile_timeout(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, load: float, factor: float
) -> None:
    monkeypatch.setattr(bench.os, "getloadavg", lambda: (load, 0.0, 0.0))
    monkeypatch.setattr(bench.os, "cpu_count", lambda: 16)
    monkeypatch.setattr(bench, "compiler_python", lambda _root: Path(sys.executable))
    deadlines: list[float] = []

    def run(command: list[str], *, cwd: Path, timeout: float) -> CompletedProcess[str]:
        assert cwd == tmp_path
        deadlines.append(timeout)
        return CompletedProcess(command, 0, "", "")

    monkeypatch.setattr(bench, "run", run)
    config = bench.Config("local", "llpc", tmp_path, remote=False)
    bench.compile_assembly(config, tmp_path / "unit.ll", tmp_path / "unit.s")
    assert deadlines == [bench.COMPILE_TIMEOUT * factor]


def test_assembly_cache_reuses_pre_timeout_policy_key(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    ll = tmp_path / "unit.ll"
    ll.write_text("define void @unit() { ret void }\n")
    benchmark = bench.Benchmark("unit", ll)
    config = bench.Config("local", "llpc", tmp_path, remote=False)
    monkeypatch.setattr(bench, "compiler_identity", lambda _config: {"test": "llpc"})
    # Model the recipe just after the deadline moved out of its key. A
    # later change to the actual compilation recipe has a different key.
    monkeypatch.setattr(bench, "COMPILE_TIMEOUT", 2700)
    monkeypatch.setattr(
        bench,
        "code_identity",
        lambda _: "14e1a19158b84fb017cf2058a8ff921f036240d782573de661794c19b309440f",
    )
    key = bench.assembly_key(config, ll)
    previous = {
        **key,
        "harness": "4bf53ae57b8f0330122ad313e4df33cac4fa931b790dd7c015952f18636dafd8",
    }
    state = tmp_path / "state"
    with bench.ArtifactStore(state).file("s", previous) as (entry, reused):
        assert not reused
        entry.write_text("retq\n")
    assert not bench.distinct_assembly([benchmark], [config], {"unit": [ll]}, state)
    assert bench.assembly(benchmark, config, ll, state).read_text() == "retq\n"


def _fake_gcc(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, header: Path
) -> list[list[str]]:
    """bench-gcc as a fake store whose compiler `run()` stands in for: it
    reads `header` for every source and writes assembly naming the source."""
    store = tmp_path / "gcc"
    (store / "bin").mkdir(parents=True)
    monkeypatch.setitem(bench.GCC, "store", str(store))
    monkeypatch.setattr(bench, "GCC_ENV", {"PATH": str(store / "bin")})
    monkeypatch.setattr(
        bench, "gcc_version", lambda tool: {"path": tool, "version": "gcc 15.3.0"}
    )
    commands: list[list[str]] = []

    def run(command: list[str], **options: object) -> CompletedProcess[str]:
        assert options.get("env") is bench.GCC_ENV
        commands.append(command)
        if "-M" in command:
            return CompletedProcess(
                command, 0, f"bench: {command[-1]} \\\n {header}\n", ""
            )
        out = Path(command[command.index("-o") + 1])
        out.write_text(f"# {command[-1]}\n", encoding="utf-8")
        return CompletedProcess(command, 0, "", "")

    monkeypatch.setattr(bench, "run", run)
    return commands


def test_cflags_join_the_march() -> None:
    assert bench.build_march("native", "") == "native"
    march = bench.build_march("haswell -mtune=znver4", "-ffast-math")
    assert bench.march_flags(march) == [
        "-march=haswell",
        "-mtune=znver4",
        "-ffast-math",
    ]
    assert bench.march_flags(bench.build_march("", "-ffast-math")) == ["-ffast-math"]
    assert bench.native_cpu(march) == bench.native_cpu("haswell")


def test_march_options_reach_the_compiler_separately() -> None:
    assert bench.march_flags("") == []
    assert bench.march_flags("znver5") == ["-march=znver5"]
    assert bench.march_flags("haswell -mtune=znver4") == [
        "-march=haswell",
        "-mtune=znver4",
    ]
    unit = bench.Unit(Path("p.cpp"), ())
    command = bench.gcc_command(
        unit, "haswell -mtune=znver4", bench.parse_config("gcc@-O2")
    )
    assert command[-3:] == ["-march=haswell", "-mtune=znver4", "-O2"]
    # Tuning does not make a named CPU the host's.
    assert bench.native_cpu("haswell -mtune=znver4") == ""
    assert bench.native_cpu("native -mtune=znver4") == bench.native_cpu("native")


def test_gcc_compiles_the_sources_with_their_flags(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    header = tmp_path / "x.h"
    header.write_text("int x;")
    commands = _fake_gcc(tmp_path, monkeypatch, header)
    source = tmp_path / "p.cpp"
    source.write_text("int main() {}")
    unit = bench.Unit(source, ("-DX=1", "-fno-define-target-os-macros", "-I/i"))
    benchmark = bench.Benchmark("p", source, multi_units=(unit,))
    config = bench.parse_config("gcc@-O2")
    state = tmp_path / "state"
    asm = bench.gcc_assembly(benchmark, config, unit, "0_p", state, "native")
    # Named like the unit's IR, linked like the other configurations.
    assert asm == state / "work" / "gcc" / "p" / "0_p.s"
    assert asm.read_text() == f"# {source}\n"
    gcc = str(tmp_path / "gcc" / "bin" / "g++")
    # The IR's flags less clang's own, then the options, which come last.
    command = [gcc, *bench.SUITE_FLAGS, "-march=native", "-DX=1", "-I/i", "-O2"]
    # C gets clang's standard, which a unit's own -std overrides.
    c_unit = bench.Unit(tmp_path / "p.c", ("-std=c99",))
    assert bench.gcc_command(c_unit, "", config)[1:] == [
        *bench.SUITE_FLAGS,
        "-std=gnu17",
        "-std=c99",
        "-O2",
    ]
    assert commands[0] == [*command, "-M", "-MT", "bench", str(source)]
    assert [*command, "-S"] == commands[1][: len(command) + 1]
    # A cache hit compiles nothing; the key follows the headers' contents.
    commands.clear()
    bench.gcc_assembly(benchmark, config, unit, "0_p", state, "native")
    assert all("-S" not in command for command in commands)
    header.write_text("int y;")
    bench.gcc_assembly(benchmark, config, unit, "0_p", state, "native")
    assert any("-S" in command for command in commands)
    with pytest.raises(RuntimeError, match="not LLVM IR"):
        ll = bench.Unit(tmp_path / "q.ll")
        bench.gcc_assembly(benchmark, config, ll, "q", state, "native")


def test_gcc_output_is_assembled_by_gcc(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    commands = _fake_gcc(tmp_path, monkeypatch, tmp_path / "unused.h")
    asm = tmp_path / "p.s"
    asm.write_text("")
    benchmark = bench.Benchmark("p", tmp_path / "p.c")
    with pytest.raises(AssertionError):
        # The link itself uses clang, without bench-gcc's environment.
        bench.link(benchmark, [asm], gcc=True)
    assert commands == [
        [
            str(tmp_path / "gcc/bin/gcc"),
            "-c",
            "-o",
            str(tmp_path / "p.objects/unit-0.o"),
            str(asm),
        ]
    ]


def test_code_sizes_select(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(LISTING + '\n[[benchmark]]\npath = "MultiSource/Benchmarks/x"\n')

    def unconfigured(_suite: Path) -> Path:
        raise AssertionError("the small set needs no suite build")

    monkeypatch.setattr(bench, "suite_build", unconfigured)
    names = [b.name for b in bench.select([], suite, listing)]
    assert "MultiSource/Benchmarks/x" not in names and len(names) == 5
    with pytest.raises(AssertionError):
        bench.select([], suite, listing, ("medium",))


def test_benchmarking_inventory_uses_upstream_configuration(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    build = tmp_path / "build.benchmarking"
    source = tmp_path / "input.ll"

    def configure(suite: Path, directory: Path, *, benchmarking_only: bool) -> Path:
        assert suite == tmp_path and benchmarking_only
        with (
            directory.with_name(
                directory.name.removesuffix(".benchmarking") + ".lock"
            ).open("a") as lock,
            pytest.raises(BlockingIOError),
        ):
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        directory.mkdir()
        (directory / "compile_commands.json").write_text(
            json.dumps([{"directory": "..", "file": source.name}])
        )
        tests = directory / "MultiSource" / "group"
        tests.mkdir(parents=True)
        (tests / "kept.test").write_text("")
        return directory

    monkeypatch.setattr(bench, "_configure_suite", configure)
    assert bench.benchmarking_inventory(tmp_path, build) == (
        {source},
        {Path("MultiSource/group/kept.test")},
    )


def test_suitability_filters_targets_and_argument_variants(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    source = tmp_path / "SingleSource" / "program"
    source.parent.mkdir()
    source.touch()
    missing = source.with_name("excluded")
    missing.touch()
    excluded_source = bench.Benchmark("excluded", missing)
    directory = tmp_path / "MultiSource" / "group"
    directory.mkdir(parents=True)
    kept = bench.Benchmark("input", source, untimed="too short")
    variant = bench.Benchmark("input@2", source, args=("2",))
    target = bench.Benchmark("MultiSource/group/kept", directory)
    removed = bench.Benchmark("MultiSource/group/removed", directory)
    skipped = bench.Benchmark("input@clock", source, skipped="clock-seeded")
    monkeypatch.setattr(
        bench,
        "benchmarking_inventory",
        lambda *_: ({source}, {Path("MultiSource/group/kept.test")}),
    )
    assert bench.suitable_benchmarks(
        [kept, variant, target, removed, skipped, excluded_source],
        tmp_path,
        include_unsuitable=False,
        explicit=False,
    ) == [kept, variant, target]
    assert "TEST_SUITE_BENCHMARKING_ONLY" in capsys.readouterr().err
    for item in (removed, skipped, excluded_source):
        with pytest.raises(SystemExit, match="--include-unsuitable"):
            bench.suitable_benchmarks(
                [item],
                tmp_path,
                include_unsuitable=False,
                explicit=True,
            )
    monkeypatch.setattr(
        bench, "benchmarking_inventory", lambda *_: pytest.fail("inventory")
    )
    assert bench.suitable_benchmarks(
        [removed, skipped],
        tmp_path,
        include_unsuitable=True,
        explicit=False,
    ) == [removed, skipped]
    local = bench.Benchmark("local", source.with_name("local.ll"))
    external = bench.Benchmark("external", source, external_build=tmp_path)
    assert bench.suitable_benchmarks(
        [local, external],
        tmp_path,
        include_unsuitable=False,
        explicit=True,
    ) == [local, external]


def test_default_selection_can_include_skipped(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    skipped = bench.Benchmark("skipped", tmp_path / "input.ll", skipped="coverage")
    monkeypatch.setattr(bench, "default_set", lambda *_: [skipped])
    assert bench.select([], tmp_path) == []
    assert bench.select([], tmp_path, include_skipped=True) == [skipped]


@pytest.mark.parametrize(
    ("path", "target", "reason"),
    [
        (
            "Bitcode/Benchmarks/Halide/blur",
            "halide_blur",
            "bitcode input is not supported",
        ),
        (
            "MicroBenchmarks/LoopVectorization",
            "LoopInterleavingBenchmarks",
            "inline asm '=*r|m' constraint is future work",
        ),
    ],
)
def test_unconfigured_inventory_exclusions(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    path: str,
    target: str,
    reason: str,
) -> None:
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(
        f'[[benchmark]]\npath = "{path}"\ntarget = "{target}"\n'
        f'code_size = "medium"\nskipped = "{reason}"\n'
    )
    monkeypatch.setattr(bench, "suite_build", lambda *_: pytest.fail("CMake"))
    assert bench.select([], tmp_path, listing, ("medium",)) == []
    items = bench.select([], tmp_path, listing, ("medium",), include_skipped=True)
    assert len(items) == 1
    item = items[0]
    assert item.name == f"{path}/{target}"
    assert item.skipped == item.unavailable == reason
    assert bench.select([path], tmp_path, listing) == items
    with pytest.raises(SystemExit, match="--include-unsuitable"):
        bench.suitable_benchmarks(
            items, tmp_path, include_unsuitable=False, explicit=True
        )
    assert (
        bench.suitable_benchmarks(
            items, tmp_path, include_unsuitable=True, explicit=True
        )
        == items
    )
    # An opt-in must not accidentally hand a directory or bitcode to clang.
    with pytest.raises(RuntimeError, match=r"supported|future work"):
        bench.prepare_benchmark(item, tmp_path / "runtime", tmp_path)
    assert not (tmp_path / "runtime").exists()


def test_unconfigured_inventory_requires_exclusion(tmp_path: Path) -> None:
    with pytest.raises(SystemExit, match="requires a skipped reason"):
        bench.catalog_benchmark(tmp_path, "Bitcode/program", {})


def test_multisource_benchmark(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    suite = tmp_path / "suite"
    build = tmp_path / "build"
    relative = "MultiSource/Benchmarks/prog"
    source = suite / relative
    source.mkdir(parents=True)
    directory = build / relative
    directory.mkdir(parents=True)
    (directory / "prog.test").write_text(
        "RUN: cd %S ; %S/prog -n 3 < input.txt\n"
        "VERIFY: %b/HashProgramOutput.sh %o\n"
        "VERIFY: %b/fpcmp-target -r 0.01 %o %S/prog.reference_output.le\n"
    )
    objects = f"{build}/{relative}/CMakeFiles/prog.dir"
    (build / "compile_commands.json").write_text(
        json.dumps(
            [
                {
                    "directory": str(build),
                    "file": f"{source}/{name}.c",
                    "output": f"{objects}/{name}.c.o",
                    "command": f"{build}/tools/timeit --summary x.time "
                    f"/usr/bin/clang -DNDEBUG -O3 -std=gnu17 -w -Werror=date-time "
                    f"-DX=1 -Iinclude -Wno-error=narrowing "
                    f"-o {objects}/{name}.c.o -c {source}/{name}.c",
                }
                for name in ("a", "b")
            ]
        )
    )
    (build / "build.ninja").write_text(
        f"build {relative}/prog: C_EXECUTABLE_LINKER__prog_Release a.o b.o\n"
        "  LINK_LIBRARIES = -lm\n"
        "  POST_BUILD = cd somewhere && cmake -E create_symlink x y\n"
        "\n"
    )
    monkeypatch.setattr(bench, "suite_build", lambda _suite: build)
    benchmark = bench.multisource_benchmark(suite, relative, {})
    assert benchmark.name == relative and benchmark.code_size == "medium"
    assert [unit.source.name for unit in benchmark.units] == ["a.c", "b.c"]
    assert benchmark.units[0].flags == (
        "-DNDEBUG",
        "-std=gnu17",
        "-DX=1",
        f"-I{build / 'include'}",
        "-Wno-error=narrowing",
    )
    assert benchmark.args == ("-n", "3")
    assert benchmark.stdin == directory / "input.txt"
    assert benchmark.run_directory == directory
    assert benchmark.fpcmp == ("-r", "0.01") and benchmark.hash_output
    assert not benchmark.exit_status_only
    assert benchmark.reference == directory / "prog.reference_output.le"
    assert benchmark.libraries == ("-lm",)
    assert benchmark.setup is not None
    assert benchmark.setup.endswith("cmake -E create_symlink x y")
    assert "cmake_object_order_depends_target_prog" in benchmark.setup


def test_singlesource_suite_settings(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    source = suite / "SingleSource/Benchmarks/Shootout/fib2.c"
    build = tmp_path / "build"
    directory = build / "SingleSource/Benchmarks/Shootout"
    directory.mkdir(parents=True)
    (directory / "Shootout-fib2.test").write_text(
        "RUN: cd %S ; %S/Shootout-fib2\n"
        "VERIFY: %b/HashProgramOutput.sh %o\n"
        "VERIFY: %b/fpcmp-target -r 0.01 %o %S/fib2.reference_output\n"
    )
    objects = directory / "CMakeFiles/Shootout-fib2.dir"
    (build / "compile_commands.json").write_text(
        json.dumps(
            [
                {
                    "directory": str(build),
                    "file": str(source),
                    "output": str(objects / "fib2.c.o"),
                    "command": f"clang -O3 -DNEEDED=1 -Iinclude "
                    f"-o {objects}/fib2.c.o -c {source}",
                }
            ]
        )
    )
    (build / "build.ninja").write_text("")
    monkeypatch.setattr(bench, "suite_build", lambda _suite: build)
    benchmark = bench.suite_benchmark(
        suite,
        "Shootout/fib2.c",
        {"suite_settings": True, "target": "Shootout-fib2", "untimed": "short"},
    )
    assert benchmark.name == "Shootout/fib2" and benchmark.code_size == "small"
    assert benchmark.source == source and not benchmark.timed
    assert benchmark.units[0].flags == ("-DNEEDED=1", f"-I{build / 'include'}")
    assert benchmark.run_directory == directory
    assert benchmark.hash_output and benchmark.fpcmp == ("-r", "0.01")
    assert benchmark.reference == directory / "fib2.reference_output"
    with pytest.raises(SystemExit, match="cannot override"):
        bench.suite_benchmark(
            suite, "Shootout/fib2.c", {"suite_settings": True, "args": ["30"]}
        )


def test_a_singlesource_directory_is_no_program(tmp_path: Path) -> None:
    """A Polybench directory names no source: it is refused rather than
    compiled as one."""
    suite = _suite(tmp_path)
    with pytest.raises(SystemExit, match="name its source file"):
        bench.suite_benchmark(suite, "Shootout")


def test_store_publishes_only_complete_artifacts(tmp_path: Path) -> None:
    store = bench.ArtifactStore(tmp_path / "state")
    key = {"flags": ["-O3"], "version": "clang 23"}
    final = store.path("ll", key)
    with (
        pytest.raises(RuntimeError),
        store.file("ll", key) as (path, reused),
    ):
        assert not reused and not final.exists()
        path.write_text("incomplete")
        raise RuntimeError("compiler failed")
    assert not final.exists() and not list(store.data.iterdir())
    with pytest.raises(RuntimeError, match="not written"), store.file("ll", key):
        pass
    with store.file("ll", key) as (path, reused):
        assert not reused and not final.exists()
        path.write_text("complete")
    assert final.read_text() == "complete"
    assert [p.name for p in store.data.iterdir()] == [final.name]
    with store.file("ll", dict(reversed(list(key.items())))) as (path, reused):
        assert reused and path == final
    assert store.path("ll", {**key, "flags": ["-O2"]}) != final


def test_store_pins_entries_into_runs(tmp_path: Path) -> None:
    """A run reads its own hard link of an entry, whose content stays when
    eviction takes the entry's name away."""
    store = bench.ArtifactStore(tmp_path / "state")
    pinned = tmp_path / "state" / "work" / "run-1" / "output.s"
    with store.file("s", "key", pin=pinned) as (path, reused):
        assert not reused
        path.write_text("assembly")
    assert pinned.stat().st_ino == store.path("s", "key").stat().st_ino
    store.path("s", "key").unlink()
    assert pinned.read_text() == "assembly"
    again = tmp_path / "state" / "work" / "run-2" / "output.s"
    with store.file("s", "key", pin=again) as (path, reused):
        assert not reused and path != again  # The entry is gone: a miss.
        path.write_text("assembly")
    with store.file("s", "key", pin=pinned) as (path, reused):
        assert reused and path == pinned
    assert pinned.stat().st_ino == again.stat().st_ino


def test_concurrent_builders_publish_one_entry(tmp_path: Path) -> None:
    """Two processes making the same entry at once, without a lock, each
    write their own temporary; the last rename wins, and both see a whole
    entry."""
    store = bench.ArtifactStore(tmp_path / "state")
    with store.file("s", "key") as (first, reused):
        assert not reused
        with store.file("s", "key") as (second, reused_inner):
            assert not reused_inner and second != first
            second.write_text("same content")
        first.write_text("same content")
    assert store.path("s", "key").read_text() == "same content"
    assert [p.name for p in store.data.iterdir()] == [store.path("s", "key").name]


def test_killed_writer_leaves_no_entry(tmp_path: Path) -> None:
    """A builder killed half-way leaves its temporary, which no reader
    takes for the entry; GC removes it once a day old."""
    state = tmp_path / "state"
    script = (
        "import os, sys\n"
        "sys.path.insert(0, sys.argv[2])\n"
        "from pathlib import Path\n"
        "import importlib.util\n"
        "spec = importlib.util.spec_from_file_location(\n"
        "    'bench', Path(sys.argv[2]) / 'scripts' / 'bench.py')\n"
        "bench = importlib.util.module_from_spec(spec)\n"
        "sys.modules['bench'] = bench\n"
        "spec.loader.exec_module(bench)\n"
        "store = bench.ArtifactStore(Path(sys.argv[1]))\n"
        "with store.file('s', 'key') as (path, reused):\n"
        "    path.write_text('part of an')\n"
        "    os._exit(9)\n"
    )
    killed = subprocess.run(
        [sys.executable, "-c", script, str(state), str(ROOT)], check=False
    )
    assert killed.returncode == 9
    [leftover] = list((state / "data").iterdir())
    assert leftover.name.startswith(".tmp-") and leftover.read_text() == "part of an"
    store = bench.ArtifactStore(state)
    with store.file("s", "key") as (path, reused):
        assert not reused
        path.write_text("whole entry")
    assert store.path("s", "key").read_text() == "whole entry"
    assert not bench.bench_cache.collect_garbage(state).removed
    old = leftover.stat().st_mtime - 2 * bench.bench_cache.DAY
    os.utime(leftover, (old, old))
    removed = bench.bench_cache.collect_garbage(state).removed
    assert [unit.paths for unit in removed] == [[leftover]]
    assert store.path("s", "key").read_text() == "whole entry"


def test_archive_entries_unpack_into_the_run(tmp_path: Path) -> None:
    store = bench.ArtifactStore(tmp_path / "state")
    first = tmp_path / "run-1" / "profile.d"
    with store.archive("profile.tar", "key", first) as (directory, reused):
        assert not reused and directory == first
        (directory / "segments").mkdir()
        (directory / "segments" / "a.csv").write_text("rows")
        (directory / "results.json").write_text("3")
    assert store.path("profile.tar", "key").is_file()
    second = tmp_path / "run-2" / "profile.d"
    with store.archive("profile.tar", "key", second) as (directory, reused):
        assert reused
        assert (directory / "segments" / "a.csv").read_text() == "rows"
    with pytest.raises(RuntimeError), store.archive("other.tar", "key", second):
        raise RuntimeError("profiler failed")
    assert not store.path("other.tar", "key").exists()


def test_perf_entry_keeps_its_measurements(tmp_path: Path) -> None:
    store = bench.ArtifactStore(tmp_path)
    key = {"exe": "abc", "events": ["cycles"]}
    with store.file("perf", key) as (path, reused):
        assert not reused
        path.write_text("[1]")
    with pytest.raises(RuntimeError), store.file("perf", key, refresh=True):
        raise RuntimeError("perf failed")
    assert store.path("perf", key).read_text() == "[1]"
    with store.file("perf", key, valid=lambda path: path.read_text() == "[2]") as (
        path,
        reused,
    ):
        assert not reused
        path.write_text("[1, 2]")
    assert store.path("perf", key).read_text() == "[1, 2]"


def test_git_identity_rejects_all_uncommitted_changes(tmp_path: Path) -> None:
    bench.checked_run(["git", "init", "-q"], tmp_path)
    source = tmp_path / "source.c"
    source.write_text("original")
    bench.checked_run(["git", "add", "source.c"], tmp_path)
    bench.checked_run(
        [
            "git",
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.com",
            "-c",
            "core.hooksPath=/dev/null",
            "commit",
            "-qm",
            "Initial",
        ],
        tmp_path,
    )
    commit = bench.git_version(tmp_path)
    assert len(commit) == 40
    untracked = tmp_path / "untracked"
    untracked.write_text("untracked")
    with pytest.raises(SystemExit, match="untracked"):
        bench.git_version(tmp_path)
    untracked.unlink()
    source.write_text("modified")
    with pytest.raises(SystemExit, match="modified"):
        bench.git_version(tmp_path)
    bench.checked_run(["git", "add", "source.c"], tmp_path)
    with pytest.raises(SystemExit, match="staged"):
        bench.git_version(tmp_path)


def _commit_all(root: Path) -> None:
    bench.checked_run(["git", "add", "-A"], root)
    bench.checked_run(
        [
            "git",
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.com",
            "-c",
            "core.hooksPath=/dev/null",
            "commit",
            "-qm",
            "Change",
        ],
        root,
    )


def test_compiler_snapshot_keys_code_not_docs(tmp_path: Path) -> None:
    root = tmp_path / "checkout"
    (root / "x86" / "gen").mkdir(parents=True)
    (root / "isel").mkdir()
    (root / "doc").mkdir()
    (root / ".gitignore").write_text("x86/gen/\n")
    (root / "cg_test.py").write_text("print('compiler')\n")
    (root / "isel" / "a.py").write_text("A = 1\n")
    (root / "isel" / "README.md").write_text("notes\n")
    (root / "doc" / "x.md").write_text("doc\n")
    (root / "x86" / "gen" / "instructions.py").write_text("I = 1\n")
    bench.checked_run(["git", "init", "-q"], root)
    _commit_all(root)
    store = bench.ArtifactStore(tmp_path / "state")
    config = bench.Config("llpc", "llpc", root)
    unpacked = tmp_path / "state" / "work" / "run-1" / "compilers" / "llpc"
    bench.snapshot_compiler(config, store, False, unpacked)
    first = config.source_sha256
    assert config.source is not None and not config.dirty
    assert (config.source / "x86" / "gen" / "instructions.py").read_text() == "I = 1\n"
    assert not (config.source / "doc").exists()
    # A commit of docs alone keeps the key.
    (root / "doc" / "x.md").write_text("more doc\n")
    (root / "isel" / "README.md").write_text("more notes\n")
    _commit_all(root)
    bench.snapshot_compiler(config, store, False, unpacked)
    assert config.source_sha256 == first
    # Uncommitted code is refused, or with allow_dirty compiled from its
    # snapshot under a key of its own; untracked compiler files count.
    (root / "isel" / "b.py").write_text("B = 2\n")
    with pytest.raises(SystemExit, match="--allow-dirty"):
        bench.snapshot_compiler(config, store, False, unpacked)
    bench.snapshot_compiler(config, store, True, unpacked)
    assert config.dirty and config.source_sha256 != first
    assert (config.source / "isel" / "b.py").read_text() == "B = 2\n"
    # The generated tables are part of the compiler.
    (root / "isel" / "b.py").unlink()
    (root / "x86" / "gen" / "instructions.py").write_text("I = 2\n")
    bench.snapshot_compiler(config, store, False, unpacked)
    assert not config.dirty and config.source_sha256 != first


def test_assembly_reuse_and_invalidation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    ll = tmp_path / "input.ll"
    ll.write_text("first input")
    benchmark = bench.Benchmark("input", ll)
    config = bench.Config("first", "llc")
    version = {"version": "llc 23"}
    monkeypatch.setattr(bench, "tool_version", lambda _tool: version.copy())
    calls: list[str] = []

    def compile_assembly(_config: object, source: Path, out: Path) -> None:
        calls.append(source.read_text(encoding="utf-8"))
        out.write_text(source.read_text(encoding="utf-8"), encoding="utf-8")

    monkeypatch.setattr(bench, "compile_assembly", compile_assembly)
    state = tmp_path / "state"
    first = bench.assembly(benchmark, config, ll, state)
    original = first.stat().st_ino
    config.label = "second"
    second = bench.assembly(benchmark, config, ll, state)
    assert second != first and second.stat().st_ino == original
    assert calls == ["first input"]
    ll.write_text("changed input")
    assert bench.assembly(benchmark, config, ll, state).stat().st_ino != original
    version["version"] = "llc 24"
    bench.assembly(benchmark, config, ll, state)
    assert calls == ["first input", "changed input", "changed input"]


def test_ir_set_reuse_and_invalidation(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    benchmark = bench.suite_benchmark(suite, "Shootout/sieve.c")
    state = tmp_path / "state"
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "clang 23"})
    calls: list[str] = []

    def unit_ir(unit: object, out: Path, march: str) -> Path:
        calls.append(march)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(str(unit), encoding="utf-8")
        return out

    monkeypatch.setattr(bench, "_unit_ir", unit_ir)
    first = bench.prepare_ir([benchmark], suite, state, "x86-64")
    assert bench.prepare_ir([benchmark], suite, state, "x86-64") == first
    assert calls == ["x86-64"]
    # Each translation unit is an entry: another selection reuses it.
    other = bench.suite_benchmark(suite, "BenchmarkGame/nsieve-bits.c")
    both = bench.prepare_ir([other, benchmark], suite, state, "x86-64")
    assert both[benchmark.name] == first[benchmark.name]
    assert calls == ["x86-64", "x86-64"]
    assert bench.prepare_ir([benchmark], suite, state, "x86-64-v2") != first
    benchmark.flags = ("-DX",)
    assert bench.prepare_ir([benchmark], suite, state, "x86-64") != first
    assert calls == ["x86-64", "x86-64", "x86-64-v2", "x86-64"]
    # A run names its IR after its programs, by links to the entries.
    links = state / "work" / "run-1" / "ir"
    named = bench.prepare_ir([benchmark], suite, state, "x86-64", links=links)
    [ll] = named[benchmark.name]
    assert ll.parent == links and ll.name == bench.ir_names(benchmark)[0]
    assert ll.read_text() == str(benchmark.units[0])


def test_runtime_inputs_invalidate_measurements(tmp_path: Path) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    data = source / "data"
    data.write_text("first")
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_text("binary")
    benchmark = bench.Benchmark("input", ll, stdin=data)
    first = bench.runtime_key(benchmark, exe, state)
    (state / "unrelated").write_text("not runtime data")
    assert bench.runtime_key(benchmark, exe, state) == first
    data.write_text("second")
    assert bench.runtime_key(benchmark, exe, state) != first
    data.write_text("first")
    benchmark.args = ("argument",)
    assert bench.runtime_key(benchmark, exe, state) != first


def test_cached_measurements(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_text("binary")
    benchmark = bench.Benchmark("input", ll)
    args = Namespace(build=state, events=("cycles",), repeat=3, remeasure_perf=False)
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "host_tool_version", lambda tool: {"version": tool})
    perf_calls: list[int] = []
    profile_calls: list[int] = []
    disturbed = [0.01]

    def perf_stat(
        _benchmark: object,
        exes: list[Path],
        _events: object,
        _pmu: str,
        _cpu: int | None,
        repeat: int,
    ) -> list[tuple[list[dict[str, float]], float, bool]]:
        perf_calls.append(repeat)
        return [([{"cycles": float(len(perf_calls))}], disturbed[0], True)] * len(exes)

    def callgrind(
        _benchmark: object, _exe: Path, out: Path, _expected_returncode: int = 0
    ) -> float:
        profile_calls.append(1)
        out.write_text("summary: 100\n", encoding="utf-8")
        return 100.0

    monkeypatch.setattr(bench, "perf_stat", perf_stat)
    monkeypatch.setattr(bench, "callgrind", callgrind)
    monkeypatch.setattr(bench, "write_callgrind_disassembly", _fake_disassembly)
    first = [([{"cycles": 1.0}], 0.01)]
    assert bench.cached_perf(benchmark, [exe], args, "", None) == first
    assert bench.cached_perf(benchmark, [exe], args, "", None) == first
    args.remeasure_perf = True
    assert bench.cached_perf(benchmark, [exe], args, "", None) == [
        ([{"cycles": 2.0}], 0.01)
    ]
    args.remeasure_perf = False
    args.repeat = 5
    bench.cached_perf(benchmark, [exe], args, "", None)
    assert perf_calls == [3, 3, 5]
    # Samples that the other thread of their core disturbed, or taken on a
    # busy machine, are measured again; the entry keeps them all.
    disturbed[0] = 0.1
    args.repeat = 7
    assert bench.cached_perf(benchmark, [exe], args, "", None)[0][1] == 0.1
    assert bench.cached_perf(benchmark, [exe], args, "", None)[0][1] == 0.1
    assert perf_calls == [3, 3, 5, 7, 7]
    disturbed[0] = 0.0
    monkeypatch.setattr(bench, "load_average", lambda: 6.0)
    bench.cached_perf(benchmark, [exe], args, "", None)
    bench.cached_perf(benchmark, [exe], args, "", None)
    assert perf_calls == [3, 3, 5, 7, 7, 7, 7]
    monkeypatch.setattr(bench, "load_average", lambda: 0.5)
    bench.cached_perf(benchmark, [exe], args, "", None)
    bench.cached_perf(benchmark, [exe], args, "", None)
    assert perf_calls == [3, 3, 5, 7, 7, 7, 7, 7]
    measurements = json.loads(exe.with_name("exe.perf.json").read_text())
    assert len(measurements["measurements"]) == 5
    assert bench.cached_callgrind(benchmark, exe, state) == 100.0
    assert bench.cached_callgrind(benchmark, exe, state) == 100.0
    assert profile_calls == [1]
    assert exe.with_name("exe.callgrind").is_symlink()
    assert exe.with_name("exe.callgrind.asm").read_text(encoding="utf-8") == "annotated"
    # Source contents, not checkout paths, identify the profiling helper.
    helper = tmp_path / "helper.ll"
    helper.write_bytes(bench.CALLGRIND_HELPER.read_bytes())
    monkeypatch.setattr(bench, "CALLGRIND_HELPER", helper)
    assert bench.cached_callgrind(benchmark, exe, state) == 100.0
    assert profile_calls == [1]
    helper.write_text(
        helper.read_text(encoding="utf-8") + "; changed\n", encoding="utf-8"
    )
    assert bench.cached_callgrind(benchmark, exe, state) == 100.0
    assert profile_calls == [1, 1]


def test_compared_samples_come_from_one_session(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Numbers that are compared were taken in turn: reused only if every
    # executable's latest samples may be and were measured together.
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    state = tmp_path / "state"
    state.mkdir()
    main, experiment = state / "main", state / "experiment"
    main.write_text("main binary")
    experiment.write_text("experiment binary")
    benchmark = bench.Benchmark("input", ll)
    args = Namespace(build=state, events=("cycles",), repeat=1, remeasure_perf=False)
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "host_tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "load_average", lambda: 0.5)
    measured: list[list[str]] = []
    disturbed = [0.0]

    def perf_stat(
        _benchmark: object,
        exes: list[Path],
        _events: object,
        _pmu: str,
        _cpu: int | None,
        _repeat: int,
    ) -> list[tuple[list[dict[str, float]], float, bool]]:
        measured.append([exe.name for exe in exes])
        return [([{"cycles": 1.0}], disturbed[0], True)] * len(exes)

    monkeypatch.setattr(bench, "perf_stat", perf_stat)
    both = [main, experiment]
    # One configuration alone reuses its own samples as before.
    bench.cached_perf(benchmark, [main], args, "", 0)
    bench.cached_perf(benchmark, [main], args, "", 0)
    bench.cached_perf(benchmark, [experiment], args, "", 0)
    assert measured == [["main"], ["experiment"]]
    # Both clean, but of different sessions: both run.
    bench.cached_perf(benchmark, both, args, "", 0)
    assert measured[-1] == ["main", "experiment"]
    # Both fresh from the same session: none runs.
    bench.cached_perf(benchmark, both, args, "", 0)
    assert len(measured) == 3
    # One stale of two: both run.
    disturbed[0] = 0.5
    args.remeasure_perf = True
    bench.cached_perf(benchmark, [main], args, "", 0)
    args.remeasure_perf = False
    disturbed[0] = 0.0
    bench.cached_perf(benchmark, both, args, "", 0)
    assert measured[-2:] == [["main"], ["main", "experiment"]]
    bench.cached_perf(benchmark, both, args, "", 0)
    assert len(measured) == 5


def test_failed_perf_is_not_cached(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_text("binary")
    benchmark = bench.Benchmark("input", ll)
    args = Namespace(build=state, events=("cycles",), repeat=1, remeasure_perf=False)
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "host_tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "perf_stat", lambda *_args: [])
    with pytest.raises(bench.PerfUnavailableError):
        bench.cached_perf(benchmark, [exe], args, "", None)
    assert not list((state / "data").iterdir())


def test_identical_outputs_reuse_measurements_across_compiler_commits(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    benchmark = bench.Benchmark("input", ll)
    config = bench.Config("first", "llpc")
    state = tmp_path / "state"
    commit = ["old commit"]
    compilations: list[str] = []
    measurements: list[str] = []
    monkeypatch.setattr(bench, "git_version", lambda _root: commit[0])
    monkeypatch.setattr(bench, "compiler_identity", lambda _root: {"source": commit[0]})
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "host_tool_version", lambda tool: {"version": tool})

    def compile_assembly(_config: object, _ll: Path, out: Path) -> None:
        compilations.append(commit[0])
        out.write_text("same assembly", encoding="utf-8")

    def perf_stat(
        _benchmark: object,
        exes: list[Path],
        _events: object,
        _pmu: str,
        _cpu: int | None,
        _repeat: int,
    ) -> list[tuple[list[dict[str, float]], float, bool]]:
        measurements.append("perf")
        return [([{"cycles": 100.0}], 0.0, True)] * len(exes)

    def callgrind(
        _benchmark: object, _exe: Path, out: Path, _expected_returncode: int = 0
    ) -> float:
        measurements.append("callgrind")
        out.write_text("summary: 200\n", encoding="utf-8")
        return 200.0

    monkeypatch.setattr(bench, "compile_assembly", compile_assembly)
    monkeypatch.setattr(bench, "perf_stat", perf_stat)
    monkeypatch.setattr(bench, "callgrind", callgrind)
    monkeypatch.setattr(bench, "write_callgrind_disassembly", _fake_disassembly)
    args = Namespace(build=state, events=("cycles",), repeat=3, remeasure_perf=False)
    for version, label in (("old commit", "first"), ("new commit", "second")):
        commit[0] = version
        config.label = label
        work_name = f"run_{label}"
        asm = bench.assembly(benchmark, config, ll, state, work_name)
        assert asm.is_relative_to(state / work_name)
        assert asm.stat().st_nlink == 2  # The entry and its pin in this run.
        exe = asm.with_suffix("")
        # Model a linker whose output is unchanged despite the new compiler.
        exe.write_bytes(asm.read_bytes())
        assert bench.cached_perf(benchmark, [exe], args, "", None) == [
            ([{"cycles": 100.0}], 0.0)
        ]
        assert bench.cached_callgrind(benchmark, exe, state) == 200.0
    assert compilations == ["old commit", "new commit"]
    assert measurements == ["perf", "callgrind"]
    assert not (state / "callgrind").exists()
    assert not (state / "s_files").exists()
    assert not (state / "callgrind_asm").exists()
    assert not (state / "perf").exists()
    perf = exe.with_name(exe.name + ".perf.json")
    assert perf.is_file() and not perf.is_symlink()


def _fake_disassembly(_profile: Path, _exe: Path, out: Path) -> None:
    out.write_text("annotated", encoding="utf-8")


def test_callgrind_instruction_counts(tmp_path: Path) -> None:
    profile = tmp_path / "profile.callgrind"
    profile.write_text(
        "cmd: /old/config/program argument\n"
        "positions: instr line\n"
        "events: Dr Ir\n"
        "ob=(1) /old/config/program\n"
        "fn=main\n"
        "0x1000 10 0 3\n"
        "+0x4 * 0 4\n"
        "cob=(2) /lib/libc.so\n"
        "calls=4 0x2000 0\n"
        "* * 0 999\n"
        "+4 +1 0 5\n"
        "-4 -1 0 2\n"
        "ob=(2)\n"
        "0x1000 0 0 900\n"
        "cob=(1)\n"
        "ob=(1)\n"
        "fn=other\n"
        "0x1000 0 0 1\n"
        "+12 * 1\n",
        encoding="utf-8",
    )
    # A reused profile may name an old configuration's identical executable.
    assert bench.callgrind_instruction_counts(profile, tmp_path / "program") == {
        0x1000: 4,
        0x1004: 6,
        0x1008: 5,
        0x100C: 0,
    }


def test_callgrind_annotation_includes_unexecuted_instructions(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    exe = tmp_path / "program"
    exe.write_bytes(b"executable")
    profile = tmp_path / "profile.callgrind"
    profile.write_text(
        f"cmd: {exe}\npositions: instr\nevents: Ir\nob={exe}\n0x1000 1234\n+4 1\n",
        encoding="utf-8",
    )
    calls: list[list[str]] = []

    def disassemble(command: list[str]) -> CompletedProcess[str]:
        calls.append(command)
        return CompletedProcess(
            command,
            0,
            f"{exe}:     file format elf64-x86-64\n\n"
            "0000000000001000 <main>:\n"
            "    1000:\txor %eax,%eax\n"
            "    1004:\tret\n"
            "    1005:\tnop\n",
            "",
        )

    monkeypatch.setattr(bench, "run", disassemble)
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "objdump 1"})
    state = tmp_path / "state"
    annotated = exe.with_name(exe.name + ".callgrind.asm")
    out = bench.cached_callgrind_disassembly(profile, exe, state, annotated)
    text = out.read_text(encoding="utf-8")
    assert "1,234      1000:\txor %eax,%eax" in text
    assert "    1      1004:\tret" in text
    assert "    0      1005:\tnop" in text
    assert "<main>:" in text
    assert str(exe) not in text
    entry = out.stat().st_ino
    assert bench.cached_callgrind_disassembly(profile, exe, state, annotated) == out
    assert out.stat().st_ino == entry
    assert len(calls) == 1
    profile.write_text(
        profile.read_text(encoding="utf-8").replace("1234", "1235"), encoding="utf-8"
    )
    bench.cached_callgrind_disassembly(profile, exe, state, annotated)
    assert out.stat().st_ino != entry
    assert len(calls) == 2


def test_instruction_mnemonics_are_normalized() -> None:
    assert bench.split_instruction("jne    1016 <_init+0x16>") == (
        "",
        "jne",
        "1016 <_init+0x16>",
    )
    assert bench.split_instruction(
        "mov    rax,QWORD PTR [rip+0x2fc1]        # 3fd0 <__gmon_start__>"
    ) == ("", "mov", "rax,QWORD PTR [rip+0x2fc1]")
    assert bench.split_instruction("rep stos QWORD PTR es:[rdi],rax") == (
        "rep",
        "stos",
        "QWORD PTR es:[rdi],rax",
    )
    assert bench.split_instruction("data16 cs nop WORD PTR [rax+rax*1+0x0]") == (
        "data16 cs",
        "nop",
        "WORD PTR [rax+rax*1+0x0]",
    )
    assert bench.split_instruction("rex.W lock xadd QWORD PTR [rdi],rax") == (
        "lock",
        "xadd",
        "QWORD PTR [rdi],rax",
    )
    assert bench.split_instruction("{vex} vpdpbusd ymm0,ymm1,ymm2") == (
        "",
        "vpdpbusd",
        "ymm0,ymm1,ymm2",
    )
    assert bench.split_instruction("vzeroupper") == ("", "vzeroupper", "")
    for mnemonic, normalized in (
        ("jne", "jcc"),
        ("jle", "jcc"),
        ("jmp", "jmp"),
        ("jrcxz", "jrcxz"),
        ("sete", "setcc"),
        ("cmovae", "cmovcc"),
        ("cmovs", "cmovcc"),
        ("fcmovb", "fcmovb"),
        ("stos", "stos"),
    ):
        assert bench.normalize_mnemonic(mnemonic) == normalized


def _profiled_program(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> tuple[Path, Path]:
    exe = tmp_path / "program"
    exe.write_bytes(b"executable")
    profile = tmp_path / "profile.callgrind"
    profile.write_text(
        f"cmd: {exe}\npositions: instr\nevents: Ir\nob={exe}\n0x1000 7\n+4 7\n",
        encoding="utf-8",
    )

    def disassemble(command: list[str]) -> CompletedProcess[str]:
        assert "intel" not in command
        return CompletedProcess(
            command,
            0,
            f"{exe}:     file format elf64-x86-64\n\n"
            "Disassembly of section .text:\n\n"
            "0000000000001000 <main>:\n"
            "    1000:\tc5 f8 77 \tvzeroupper\n"
            "    1004:\t3e 75 f9 \tnotrack jne    1000 <main>\n"
            "    1006:\t8b 05 10 00 00 00 \tmov    0x10(%rip),%eax        # 2000 <g>\n",
            "",
        )

    monkeypatch.setattr(bench, "run", disassemble)
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "tool 1"})
    return profile, exe


def test_instruction_rows(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    profile, exe = _profiled_program(tmp_path, monkeypatch)
    assert bench.instruction_rows(profile, exe) == [
        ("main", 0x1000, 7, "", "vzeroupper", "", "vzeroupper", None, None, 3),
        ("main", 0x1004, 7, "notrack", "jne", "1000 <main>", "jcc", None, None, 3),
        ("main", 0x1006, 0, "", "mov", "0x10(%rip),%eax", "mov", None, None, 6),
    ]


def test_instruction_db_appends_runs(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    # A duckdb that cannot load its library (libstdc++ missing outside a
    # Nix shell) raises ImportError, not ModuleNotFoundError.
    duckdb = pytest.importorskip("duckdb", exc_type=ImportError)
    profile, exe = _profiled_program(tmp_path, monkeypatch)
    rows = bench.cached_instruction_rows(profile, exe, tmp_path / "state")
    config = bench.Config("base", "llc")
    program = bench.ProfiledProgram("fib", config, exe, rows, "dynamorio")
    database = tmp_path / "db" / "instructions.duckdb"
    for _ in range(2):
        bench.write_instruction_db(
            database, [program], "bench.py fib", 3, "native", {"fib": "abc"}
        )
        with duckdb.connect(str(database), read_only=True) as connection:
            assert connection.execute(
                "select profiler from latest_programs"
            ).fetchall() == [("dynamorio",)]
    with duckdb.connect(str(database), read_only=True) as connection:
        assert connection.execute(
            "select program, run, benchmark, config, compiler, ir_sha256 "
            "from latest_programs"
        ).fetchall() == [(2, 2, "fib", "base", "tool 1", "abc")]
        assert connection.execute(
            "select normalized, sum(count) from instructions join latest_programs "
            "using (program) group by normalized order by normalized"
        ).fetchall() == [("jcc", 7), ("mov", 0), ("vzeroupper", 7)]
        # Executed bytes.
        assert connection.execute(
            "select sum(count * size) from instructions join latest_programs "
            "using (program)"
        ).fetchone() == (42,)
        assert connection.execute("select count(*) from instructions").fetchone() == (
            6,
        )


def test_callgrind_annotation_rejects_profiles_without_instruction_positions(
    tmp_path: Path,
) -> None:
    profile = tmp_path / "profile.callgrind"
    profile.write_text("positions: line\nevents: Ir\n", encoding="utf-8")
    with pytest.raises(RuntimeError, match="instruction positions"):
        bench.callgrind_instruction_counts(profile, tmp_path / "program")


def test_explicit_source_paths_preserve_configured_entries(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(LISTING, encoding="utf-8")
    selected = bench.select(["Shootout/fib2.c"], suite, listing)
    assert [b.name for b in selected] == ["Shootout/fib2", "Shootout/fib2@30"]
    assert selected[0].flags == ("-DX",)
    assert selected[1].args == ("30",) and not selected[1].timed
    assert bench.select(["Shootout/fib2.c", "fib2"], suite, listing) == selected


def test_explicit_unlisted_source_path_uses_defaults(tmp_path: Path) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text('[[benchmark]]\npath = "Shootout/fib2.c"\n', encoding="utf-8")
    (selected,) = bench.select(["Shootout/sieve.c"], suite, listing)
    assert selected.name == "Shootout/sieve" and selected.flags == ()


def test_explicit_source_avoids_unrelated_multisource_setup(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path)
    listing = tmp_path / "benchmarks.toml"
    listing.write_text(
        LISTING + '\n[[benchmark]]\npath = "MultiSource/Benchmarks/x"\n',
        encoding="utf-8",
    )

    def unrelated(_suite: Path, _path: str, _entry: object) -> object:
        raise AssertionError("unrelated MultiSource entry must not be configured")

    monkeypatch.setattr(bench, "multisource_benchmark", unrelated)
    assert bench.select(["Shootout/fib2.c"], suite, listing)[0].flags == ("-DX",)


def test_dhrystone_source_paths_preserve_required_flags(tmp_path: Path) -> None:
    for filename in ("dry.c", "fldry.c"):
        source = tmp_path / "SingleSource" / "Benchmarks" / "Dhrystone" / filename
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_text("source", encoding="utf-8")
        (selected,) = bench.select([f"Dhrystone/{filename}"], tmp_path)
        assert selected.flags == ("-Wno-implicit-int",)


def test_setup_failure_precedes_missing_reference(tmp_path: Path) -> None:
    benchmark = bench.Benchmark(
        "sqlite3",
        tmp_path / "sqlite3.c",
        reference=tmp_path / "missing.reference_output",
        setup=shlex.join(
            [
                sys.executable,
                "-c",
                "import sys; sys.stderr.write('TCL_TCLSH-NOTFOUND'); sys.exit(1)",
            ]
        ),
    )
    with pytest.raises(RuntimeError, match=r"setup exited 1.*TCL_TCLSH-NOTFOUND"):
        bench.prepare_benchmark(benchmark)


def test_missing_reference_is_reported_during_setup(tmp_path: Path) -> None:
    benchmark = bench.Benchmark(
        "sqlite3",
        tmp_path / "sqlite3.c",
        reference=tmp_path / "missing.reference_output",
    )
    with pytest.raises(FileNotFoundError):
        bench.prepare_benchmark(benchmark)


def test_suite_setup_creates_lit_output_directory(tmp_path: Path) -> None:
    runtime = tmp_path / "runtime"
    runtime.mkdir()
    benchmark = bench.Benchmark(
        "sim",
        tmp_path / "sim.c",
        workdir=runtime,
        setup=shlex.join([sys.executable, "-c", "pass"]),
    )
    assert bench.prepare_benchmark(benchmark) is None
    assert (runtime / "Output").is_dir()
    # Preparing an existing runtime directory is safe to repeat.
    assert bench.prepare_benchmark(benchmark) is None


@pytest.mark.parametrize("file_input", [False, True])
def test_benchmark_children_disable_core_dumps_without_changing_parent(
    tmp_path: Path, file_input: bool
) -> None:
    parent_limit = resource.getrlimit(resource.RLIMIT_CORE)
    input_file = tmp_path / "input"
    input_file.write_text("file input\n", encoding="utf-8")
    benchmark = bench.Benchmark(
        "program",
        tmp_path / "program.ll",
        stdin=input_file if file_input else None,
        numbers=0 if file_input else 1,
    )
    result = bench.run_with_input(
        benchmark,
        [
            sys.executable,
            "-c",
            "import resource, sys; print(resource.getrlimit(resource.RLIMIT_CORE)[0]); "
            "print(sys.stdin.read())",
        ],
        capture=True,
    )
    assert result.returncode == 0
    assert result.stdout.splitlines() == [
        "0",
        "file input" if file_input else "-300",
        "",
    ]
    assert resource.getrlimit(resource.RLIMIT_CORE) == parent_limit


@pytest.mark.parametrize(
    "returncode, expected, successful",
    [
        (0, 0, True),
        (5, 5, True),
        (5, 0, False),
        (-4, -4, False),
    ],
)
def test_callgrind_checks_native_exit_before_accepting_summary(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    returncode: int,
    expected: int,
    successful: bool,
) -> None:
    out = tmp_path / "profile.callgrind"
    benchmark = bench.Benchmark("program", tmp_path / "program.ll")

    def partial_profile(
        _benchmark: object, command: list[str], capture: bool, timeout: float
    ) -> CompletedProcess[str]:
        assert not capture and timeout == bench.CALLGRIND_TIMEOUT
        raw = next(
            arg.split("=", 1)[1]
            for arg in command
            if arg.startswith("--callgrind-out-file=")
        )
        Path(raw.replace("%p", "123")).write_text("summary: 100\n", encoding="utf-8")
        return CompletedProcess(command, returncode, "", "profile diagnostic")

    monkeypatch.setattr(bench, "run_with_input", partial_profile)
    if successful:
        assert bench.callgrind(benchmark, tmp_path / "exe", out, expected) == 100.0
    else:
        with pytest.raises(RuntimeError, match="callgrind exited"):
            bench.callgrind(benchmark, tmp_path / "exe", out, expected)


def test_crashed_callgrind_profile_is_not_published(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "program.ll"
    ll.write_text("IR", encoding="utf-8")
    benchmark = bench.Benchmark("program", ll)
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_bytes(b"binary")
    # Links from an older executable must not look like a current successful run.
    exe.with_name("exe.callgrind").write_text("stale", encoding="utf-8")
    exe.with_name("exe.callgrind.asm").write_text("stale", encoding="utf-8")

    def partial_profile(
        _benchmark: object, command: list[str], capture: bool, timeout: float
    ) -> CompletedProcess[str]:
        assert not capture and timeout == bench.CALLGRIND_TIMEOUT
        out = Path(
            next(
                arg.removeprefix("--callgrind-out-file=")
                for arg in command
                if arg.startswith("--callgrind-out-file=")
            )
        )
        out.write_text("summary: 123\n", encoding="utf-8")
        return CompletedProcess(command, -4, "", "valgrind: Unrecognised instruction")

    monkeypatch.setattr(bench, "run_with_input", partial_profile)
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    with pytest.raises(RuntimeError, match="Unrecognised instruction"):
        bench.cached_callgrind(benchmark, exe, state)
    assert not list((state / "data").glob("*.callgrind"))
    assert not list((state / "data").glob("*.tmp"))
    assert not exe.with_name("exe.callgrind").exists()
    assert not exe.with_name("exe.callgrind.asm").exists()


def test_clang_failure_affects_only_its_program(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    suite = _suite(tmp_path / "suite")
    good = bench.suite_benchmark(suite, "Shootout/sieve.c")
    bad = bench.suite_benchmark(suite, "Shootout/fib2.c")
    monkeypatch.setattr(bench, "git_version", lambda _root: "commit")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: {"version": "clang 23"})

    def unit_ir(unit: bench.Unit, out: Path, _march: str) -> Path:
        if unit.source.name == "fib2.c":
            raise RuntimeError("clang: 7 errors generated.")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(str(unit), encoding="utf-8")
        return out

    monkeypatch.setattr(bench, "_unit_ir", unit_ir)
    irs = bench.prepare_ir([bad, good], suite, tmp_path / "state", "x86-64", 2)
    assert irs[bad.name] == "clang: 7 errors generated."
    good_ir = irs[good.name]
    assert isinstance(good_ir, list) and good_ir[0].exists()
    # A failure is no entry: it is tried again, and the good IR reused.
    assert bench.prepare_ir([bad, good], suite, tmp_path / "state", "x86-64") == irs


def test_setup_error_does_not_stop_other_benchmarks(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    good_source = tmp_path / "good.ll"
    good_source.write_text("IR", encoding="utf-8")
    good = bench.Benchmark("good", good_source)
    bad = bench.Benchmark(
        "sqlite3",
        tmp_path / "sqlite3.c",
        reference=tmp_path / "missing.reference_output",
    )
    monkeypatch.setattr(bench, "select", lambda *_args: [bad, good])

    def ready_ir(
        benchmarks: list[object],
        _suite: Path,
        _build: Path,
        _march: str,
        _jobs: int = 1,
        links: Path | None = None,
        lto: str = "off",
    ) -> dict[str, list[Path]]:
        assert benchmarks == [good] and links is not None and lto == "off"
        return {"good": [good_source]}

    monkeypatch.setattr(bench, "prepare_ir", ready_ir)
    monkeypatch.setattr(bench, "assembly", lambda *_args: tmp_path / "good.s")
    monkeypatch.setattr(
        bench, "measure", lambda *_args: (bench.Result("good", "llc"), "exit 0\n", [])
    )
    monkeypatch.setattr(bench, "report", lambda *_args, **_options: None)
    args = Namespace(
        benchmarks=["bad.ll", "good.ll"],
        suite=tmp_path,
        set=None,
        code_size="all",
        config=["llc"],
        core="any",
        cpu=None,
        no_run=True,
        all_offsets=False,
        offsets=1,
        repeat=1,
        build=tmp_path / "state",
        march="",
        build_jobs=1,
        profile_jobs=1,
        remote_jobs=1,
        work_name="work",
        events=(),
        callgrind=False,
        html=None,
        json=tmp_path / "report.json",
    )
    with pytest.raises(SystemExit) as error:
        bench.run_benchmarks(args)
    assert error.value.code == 1
    results = json.loads(args.json.read_text(encoding="utf-8"))["results"]
    assert [(result["benchmark"], result["status"]) for result in results] == [
        ("sqlite3", "SETUP"),
        ("good", "ok"),
    ]


def test_callgrind_ignores_old_unverified_cache_entries(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "program.ll"
    ll.write_text("IR", encoding="utf-8")
    benchmark = bench.Benchmark("program", ll)
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_bytes(b"binary")
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    # The historical key did not say whether the process exit was checked.
    old_key = {
        "runtime": bench.runtime_key(benchmark, exe, state),
        "tool": bench.tool_version("valgrind"),
        "options": ["--tool=callgrind", "--dump-instr=yes"],
        "cpu_identity": bench.cpu_identity(),
    }
    # Entries were directories then, of the same naming scheme.
    old = state / "data" / f"{bench.digest(['callgrind', old_key])}.callgrind"
    old.mkdir(parents=True)
    (old / "results.json").write_text("123", encoding="utf-8")
    (old / "profile.callgrind").write_text("partial", encoding="utf-8")
    calls: list[int] = []

    def complete_profile(
        _benchmark: object, _exe: Path, out: Path, expected: int
    ) -> float:
        calls.append(expected)
        out.write_text("complete", encoding="utf-8")
        return 321.0

    monkeypatch.setattr(bench, "callgrind", complete_profile)
    monkeypatch.setattr(bench, "write_callgrind_disassembly", _fake_disassembly)
    assert bench.cached_callgrind(benchmark, exe, state) == 321.0
    assert calls == [0]
    assert (old / "results.json").read_text(encoding="utf-8") == "123"


def test_private_workspaces_with_same_group(tmp_path: Path) -> None:
    first = bench.create_work_directory(tmp_path, "work")
    second = bench.create_work_directory(tmp_path, "work")
    assert first != second
    assert (tmp_path / first).is_dir() and (tmp_path / second).is_dir()
    assert Path(first).parent == Path(second).parent == Path("work")
    # Each is held while this process lives: no GC removes it.
    for name in (first, second):
        lock = (tmp_path / name / bench.bench_cache.RUN_LOCK).open("a")
        with pytest.raises(BlockingIOError):
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        lock.close()
    while bench.WORK_LOCKS:
        os.close(bench.WORK_LOCKS.pop())


def test_archive_trees_are_shared_by_links(tmp_path: Path) -> None:
    store = bench.ArtifactStore(tmp_path / "state")
    runs = tmp_path / "state" / "work"
    prepared: list[Path] = []

    def prepare(tree: Path) -> None:
        prepared.append(tree)
        (tree / "made.pyc").write_text("bytecode")

    assert not store.link_tree("source.tar", "k", runs / "run-0", prepare)
    with store.archive("source.tar", "k", runs / "run-0") as (path, cached):
        assert not cached
        (path / "pkg").mkdir()
        (path / "pkg" / "module.py").write_text("code")
    for run in ("run-1", "run-2"):
        assert store.link_tree("source.tar", "k", runs / run / "src", prepare)
    # The tree is unpacked and prepared once, under a temporary name.
    assert len(prepared) == 1 and prepared[0].name.startswith(".tmp-")
    first, second = (runs / run / "src" for run in ("run-1", "run-2"))
    assert (first / "pkg" / "module.py").read_text() == "code"
    for name in ("pkg/module.py", "made.pyc"):
        assert (first / name).stat().st_ino == (second / name).stat().st_ino
    tree = store.path("source.tree", "k")
    assert tree.is_dir() and (tree / "made.pyc").exists()


def test_runtime_snapshot_is_private_and_stable(tmp_path: Path) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "input.ll"
    ll.write_text("IR")
    data = source / "data"
    data.write_text("input")
    state = tmp_path / "state"
    exe = state / "exe"
    state.mkdir()
    exe.write_text("binary")
    first = bench.Benchmark("first", ll, stdin=data)
    second = bench.Benchmark("second", ll, stdin=data)
    bench.prepare_benchmark(first, state / "first-runtime", state)
    bench.prepare_benchmark(second, state / "second-runtime", state)
    # The private copy keeps the suite directory's name, which lambda prints.
    assert first.stdin == state / "first-runtime/source/data"
    assert first.run_directory.name == "source"
    key = bench.runtime_key(first, exe, state)
    assert bench.runtime_key(second, exe, state) == key
    (first.run_directory / "output").write_text("output")
    (first.run_directory / "data").write_text("changed")
    assert (second.run_directory / "data").read_text() == "input"
    assert data.read_text() == "input"
    # Other output files never enter the initial runtime snapshot.
    first.stdin = second.stdin
    assert bench.runtime_key(first, exe, state) == key


def test_timing_lock_is_exclusive(tmp_path: Path) -> None:
    path = tmp_path / "perf.lock"
    code = (
        "import fcntl,sys; "
        "f=open(sys.argv[1],'a'); print('ready',flush=True); "
        "fcntl.flock(f,fcntl.LOCK_EX); print('acquired',flush=True)"
    )
    with bench.file_lock(path):
        child = subprocess.Popen(
            [sys.executable, "-c", code, str(path)],
            stdout=subprocess.PIPE,
            text=True,
        )
        assert child.stdout is not None
        assert child.stdout.readline().strip() == "ready"
        assert child.poll() is None
    output, _ = child.communicate(timeout=10)
    assert output.strip() == "acquired"
    assert child.returncode == 0


def test_only_fresh_perf_holds_timing_lock(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    ll = tmp_path / "input.ll"
    ll.write_text("IR")
    state = tmp_path / "state"
    state.mkdir()
    exe = state / "exe"
    exe.write_text("binary")
    benchmark = bench.Benchmark("input", ll)
    args = Namespace(build=state, events=("cycles",), repeat=1, remeasure_perf=False)
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    monkeypatch.setattr(bench, "host_tool_version", lambda tool: {"version": tool})
    calls = []

    def perf(*_args: object) -> list[tuple[list[dict[str, float]], float, bool]]:
        with (
            (state / "perf.lock").open("a") as lock,
            pytest.raises(BlockingIOError),
        ):
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        calls.append("perf")
        return [([{"cycles": 1.0}], 0.0, True)]

    monkeypatch.setattr(bench, "perf_stat", perf)
    bench.cached_perf(benchmark, [exe], args, "", None)
    with bench.file_lock(state / "perf.lock"):
        # Cached results do not attempt a second flock on the held timing lock.
        bench.cached_perf(benchmark, [exe], args, "", None)
    assert calls == ["perf"]


@pytest.mark.parametrize("options", [["--no-run"], ["-e", "", "--callgrind"]])
def test_non_timing_invocations_ignore_held_timing_lock(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, options: list[str]
) -> None:
    state = tmp_path / "state"
    visited = []

    def run_benchmarks(args: Namespace) -> None:
        visited.append(args.work_name)
        assert (state / args.work_name).is_dir()
        assert not (state / "work.lock").exists()

    monkeypatch.setattr(bench, "run_benchmarks", run_benchmarks)
    monkeypatch.setattr(
        sys, "argv", ["bench.py", "--state", str(state), *options, "input.ll"]
    )
    with bench.file_lock(state / "perf.lock"):
        bench.main()
    assert len(visited) == 1


def test_suite_configuration_has_its_own_lock(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    directory = tmp_path / "suite-build"
    monkeypatch.setattr(bench, "SUITE_BUILD", directory)

    def configure(_suite: Path) -> Path:
        with (
            directory.with_name(
                directory.name.removesuffix(".benchmarking") + ".lock"
            ).open("a") as lock,
            pytest.raises(BlockingIOError),
        ):
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return directory

    monkeypatch.setattr(bench, "_configure_suite", configure)
    assert bench.suite_build(tmp_path) == directory


def _commit_fixture(root: Path) -> None:
    bench.checked_run(["git", "add", "."], root)
    bench.checked_run(
        [
            "git",
            "-c",
            "user.name=Fixture",
            "-c",
            "user.email=fixture@example.com",
            "commit",
            "-qm",
            "fixture",
        ],
        root,
    )


def test_compiler_content_identity_across_checkouts_and_doc_commits(
    tmp_path: Path,
) -> None:
    root = tmp_path / "first"
    root.mkdir()
    bench.checked_run(["git", "init", "-q"], root)
    for name in (
        "cg_test.py",
        "x86/policy.py",
        "analysis/block_frequency.py",
        "llvm_print/print.py",
        "llvm_analysis/recurrence.py",
        "doc/note.md",
        "test/example.py",
        "scripts/bench.py",
        "ir/tests/test_example.py",
        "x86/policy.toml",
    ):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("first\n")
    (root / ".gitignore").write_text("x86/gen/\n")
    _commit_fixture(root)
    other = tmp_path / "second"
    bench.checked_run(["git", "clone", "-q", str(root), str(other)])
    for checkout in (root, other):
        generated = checkout / "x86/gen/instructions.py"
        generated.parent.mkdir(parents=True)
        generated.write_text("generated\n")
    first = bench.compiler_identity(bench.Config("llpc", "llpc", root))
    assert bench.compiler_identity(bench.Config("llpc", "llpc", other)) == first
    for name in (
        "doc/note.md",
        "test/example.py",
        "scripts/bench.py",
        "ir/tests/test_example.py",
    ):
        (root / name).write_text("documentation/testing changes\n")
    _commit_fixture(root)
    assert bench.compiler_identity(bench.Config("llpc", "llpc", root)) == first
    (root / "llvm_print/print.py").write_text("changed printer\n")
    _commit_fixture(root)
    helper_changed = bench.compiler_identity(bench.Config("llpc", "llpc", root))
    assert helper_changed != first
    (root / "x86/policy.toml").write_text("changed data\n")
    _commit_fixture(root)
    assert bench.compiler_identity(bench.Config("llpc", "llpc", root)) != helper_changed
    (other / "x86/gen/instructions.py").write_text("changed generated table\n")
    assert bench.compiler_identity(bench.Config("llpc", "llpc", other)) != first
    (root / "doc/note.md").write_text("uncommitted\n")
    with pytest.raises(SystemExit, match="modified"):
        bench.compiler_identity(bench.Config("llpc", "llpc", root))


def test_compiler_manifest_covers_local_imports() -> None:
    for name in bench.checked_run(["git", "ls-files", "-z"], ROOT).split("\0"):
        path = ROOT / name
        if (
            path.suffix != ".py"
            or not bench.compiler_source_file(name)
            or "gen" in path.parts
        ):
            continue
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            modules: list[str] = []
            if isinstance(node, ast.Import):
                modules = [alias.name for alias in node.names]
            elif isinstance(node, ast.ImportFrom) and not node.level and node.module:
                modules = [node.module]
            for module in modules:
                prefix = module.split(".")[0]
                if (ROOT / prefix).is_dir():
                    assert prefix in bench.COMPILER_DIRECTORIES, (path, module)
                elif (ROOT / (prefix + ".py")).exists():
                    assert bench.compiler_source_file(prefix + ".py"), (path, module)


def test_llpc_key_ignores_shell_checkout_labels(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    ll = tmp_path / "input.ll"
    ll.write_text("IR")
    config = bench.Config("llpc", "llpc")
    monkeypatch.setattr(bench, "compiler_identity", lambda _root: {"source": "same"})
    monkeypatch.setattr(bench, "CLANG_ENV", {"PWD": "/one", "PYTHONHASHSEED": "1"})
    first = bench.assembly_key(config, ll)
    monkeypatch.setattr(bench, "CLANG_ENV", {"PWD": "/two", "PYTHONHASHSEED": "1"})
    assert bench.assembly_key(config, ll) == first
    bench.CLANG_ENV["PYTHONHASHSEED"] = "2"
    assert bench.assembly_key(config, ll) != first


def test_llpc_key_includes_options(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    ll = tmp_path / "input.ll"
    ll.write_text("IR")
    monkeypatch.setattr(bench, "compiler_identity", lambda _root: {"source": "same"})
    plain = bench.assembly_key(bench.Config("llpc", "llpc"), ll)
    option = bench.assembly_key(bench.Config("exp", "llpc", args=("--x",)), ll)
    assert plain != option
    assert plain["flags"] == [] and option["flags"] == ["--x"]


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang"),
    reason="needs native Linux clang linker",
)
def test_link_is_content_deterministic_across_workspaces(tmp_path: Path) -> None:
    source = tmp_path / "source.c"
    source.write_text(
        "__attribute__((noinline)) static int f(int x) { return x + 1; }\n"
        "int main(void) { return f(1); }\n"
    )
    original = tmp_path / "original.s"
    bench.checked_run(["clang", "-S", "-o", str(original), str(source)])
    benchmark = bench.Benchmark("input", source)
    hashes = []
    for name in ("first", "second"):
        asm = tmp_path / name / "input.s"
        asm.parent.mkdir()
        # Without .file, the linker supplies STT_FILE for local symbols using
        # clang's temporary object name unless the harness names objects itself.
        asm.write_text(
            "\n".join(
                line
                for line in original.read_text().splitlines()
                if not line.lstrip().startswith(".file")
            )
            + "\n"
        )
        hashes.append(bench.file_hash(bench.link(benchmark, [asm])))
    assert hashes[0] == hashes[1]


def test_link_key_misses_on_any_input_change(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Everything that decides the linked image is in its key: the ordered
    assembly contents, assembler, linker, their environments, libraries,
    flags and padding. The paths of the assembly are not."""
    versions = {"clang": "clang 23", "clang++": "clang++ 23", "gcc": "gcc 15"}
    monkeypatch.setattr(
        bench, "tool_version", lambda tool: {"path": tool, "version": versions[tool]}
    )
    monkeypatch.setattr(
        bench, "gcc_version", lambda tool: {"path": tool, "version": versions[tool]}
    )
    monkeypatch.setitem(bench.GCC, "store", "/nix/store/gcc")
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": "/bin", "NIX_LDFLAGS": "-L/a"})
    monkeypatch.setattr(bench, "GCC_ENV", {"PATH": "/gcc/bin"})
    first, second = tmp_path / "a.s", tmp_path / "b.s"
    first.write_text("\t.text\nmain:\n\tret\n")
    second.write_text("\t.data\nx:\n\t.long 1\n")
    library = tmp_path / "libx.a"
    library.write_bytes(b"archive")
    benchmark = bench.Benchmark("p", tmp_path / "p.c", libraries=(str(library), "-lz"))

    def key(asms: list[Path], **flags: bool) -> str:
        return bench.digest(
            bench.link_key(
                benchmark,
                asms,
                relocations=flags.get("relocations", False),
                gcc=flags.get("gcc", False),
            )
        )

    base = key([first, second])
    # Elsewhere, under other names: the same image.
    moved = tmp_path / "other" / "unit.s"
    moved.parent.mkdir()
    shutil.copyfile(first, moved)
    assert key([moved, second]) == base
    monkeypatch.setitem(bench.CLANG_ENV, "TERM", "xterm")
    assert key([first, second]) == base
    changes = [
        key([second, first]),
        key([first]),
        key([first, second], relocations=True),
        key([first, second], gcc=True),
        key([bench.padded(first, 64), second]),
    ]
    first.write_text("\t.text\nmain:\n\tnop\n\tret\n")
    changes.append(key([first, second]))
    first.write_text("\t.text\nmain:\n\tret\n")
    assert key([first, second]) == base
    library.write_bytes(b"other archive")
    changes.append(key([first, second]))
    library.write_bytes(b"archive")
    benchmark.libraries = (str(library),)
    changes.append(key([first, second]))
    benchmark.libraries = (str(library), "-lz")
    # C++ links with clang++.
    with monkeypatch.context() as context:
        context.setattr(bench, "compiler", lambda _benchmark: "clang++")
        changes.append(key([first, second]))
    versions["clang"] = "clang 23.1"
    changes.append(key([first, second]))
    versions["clang"] = "clang 23"
    bench.CLANG_ENV["NIX_LDFLAGS"] = "-L/b"
    changes.append(key([first, second]))
    bench.CLANG_ENV["NIX_LDFLAGS"] = "-L/a"
    bench.GCC_ENV["PATH"] = "/gcc2/bin"
    changes.append(key([first, second], gcc=True))
    versions["gcc"] = "gcc 15.3"
    changes.append(key([first, second], gcc=True))
    assert key([first, second]) == base
    assert len({base, *changes}) == len(changes) + 1


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang") or not shutil.which("objdump"),
    reason="needs native Linux clang linker and objdump",
)
def test_link_cache_hits_verifies_and_relinks(tmp_path: Path) -> None:
    """A second run's link of the same assembly takes the image from the
    state, through a hard link; an image that changed is linked again."""
    source = tmp_path / "src" / "source.c"
    source.parent.mkdir()
    source.write_text(
        "__attribute__((noinline)) int f(int x) { return x + 1; }\n"
        "int main(void) { return f(1) - 2; }\n"
    )
    original = tmp_path / "original.s"
    bench.checked_run(["clang", "-O1", "-S", "-o", str(original), str(source)])
    benchmark = bench.Benchmark("input", source)
    state = tmp_path / "state"
    asms = []
    for name in ("run-1", "run-2", "run-3"):
        asm = tmp_path / name / "input.s"
        asm.parent.mkdir()
        shutil.copyfile(original, asm)
        asms.append(asm)
    uses = bench.CACHE_USES.copy()

    def made(hit: bool) -> int:
        return bench.CACHE_USES["link", hit] - uses["link", hit]

    plain = bench.link(benchmark, [original])
    cold = bench.link(benchmark, [asms[0]], state=state)
    assert (made(True), made(False)) == (0, 1)
    assert cold.with_name("input.objects").is_dir()
    sizes = bench.object_code_sizes(benchmark, [asms[0]], cold, state=state)
    warm = bench.link(benchmark, [asms[1]], state=state)
    assert (made(True), made(False)) == (1, 1)
    assert warm.read_bytes() == cold.read_bytes() == plain.read_bytes()
    assert os.access(warm, os.X_OK)
    assert warm.stat().st_ino == cold.stat().st_ino
    assert not warm.with_name("input.objects").exists()
    # What measurements are keyed by is that of a direct link.
    assert bench.executable_identity(warm) == bench.executable_identity(plain)
    assert bench.runtime_key(benchmark, warm, state) == bench.runtime_key(
        benchmark, plain, state
    )
    # The code sizes come from the state too, without the objects.
    assert bench.object_code_sizes(benchmark, [asms[1]], warm, state=state) == sizes
    assert bench.object_code_sizes(benchmark, [original], plain) == sizes
    # Padding is other content and another image.
    bench.link(benchmark, [bench.padded(asms[1], 64)], state=state)
    assert (made(True), made(False)) == (1, 2)
    # An image whose content changed is not used, and is replaced.
    image = state / "data" / f"{bench.digest(['exe', bench.file_hash(plain)])}.exe"
    assert image.stat().st_ino == cold.stat().st_ino
    image.unlink()
    image.write_bytes(b"not the program")
    relinked = bench.link(benchmark, [asms[2]], state=state)
    assert (made(True), made(False)) == (1, 3)
    assert relinked.read_bytes() == plain.read_bytes()
    assert image.read_bytes() == plain.read_bytes()
    assert bench.run([str(relinked)]).returncode == 0
    assert bench.link(benchmark, [asms[0]], state=state).read_bytes() == (
        plain.read_bytes()
    )
    assert (made(True), made(False)) == (2, 3)


def test_object_key_misses_on_assembler_flags_and_environment(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    versions = {"clang": "clang 23", "gcc": "gcc 15"}
    monkeypatch.setattr(
        bench, "assembler", lambda _benchmark, gcc: "gcc" if gcc else "clang"
    )
    monkeypatch.setattr(bench, "tool_version", lambda tool: versions[tool])
    monkeypatch.setattr(bench, "gcc_version", lambda tool: {"version": versions[tool]})
    monkeypatch.setitem(bench.GCC, "store", "/nix/store/gcc")
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": "/clang/bin"})
    monkeypatch.setattr(bench, "GCC_ENV", {"PATH": "/gcc/bin"})
    asm = tmp_path / "a.s"
    asm.write_text("ret\n")
    benchmark = bench.Benchmark("input", tmp_path / "input.ll")
    base = bench.object_key(benchmark, [asm], gcc=False)
    moved = tmp_path / "other.s"
    moved.write_bytes(asm.read_bytes())
    assert bench.object_key(benchmark, [moved], gcc=False) == base
    versions["clang"] = "clang 23.1"
    assert bench.object_key(benchmark, [asm], gcc=False) != base
    versions["clang"] = "clang 23"
    bench.CLANG_ENV["NIX_CFLAGS_COMPILE"] = "-march=x86-64-v3"
    assert bench.object_key(benchmark, [asm], gcc=False) != base
    bench.CLANG_ENV.pop("NIX_CFLAGS_COMPILE")
    assert bench.object_key(benchmark, [asm], gcc=True) != base
    command = bench.assemble_command
    with monkeypatch.context() as context:
        context.setattr(
            bench,
            "assemble_command",
            lambda *args, **kwargs: [*command(*args, **kwargs), "-g"],
        )
        assert bench.object_key(benchmark, [asm], gcc=False) != base
    assert bench.object_key(benchmark, [asm], gcc=False) == base
    asm.write_text("nop\nret\n")
    assert bench.object_key(benchmark, [asm], gcc=False) != base


def test_object_cache_reassembles_only_changed_or_corrupt_units(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A changed link input does not reassemble its 698 unchanged siblings.
    Duplicate content shares a blob even at another unit index; corruption
    falls back to assembly without overwriting existing pins in place."""
    calls: list[str] = []

    def assemble(command: list[str], **_kwargs: object) -> CompletedProcess[str]:
        assert command[1:3] == ["-c", "-o"]
        asm = Path(command[-1])
        calls.append(asm.name)
        Path(command[3]).write_bytes(b"object:" + asm.read_bytes())
        return CompletedProcess(command, 0, "", "")

    monkeypatch.setattr(bench, "run", assemble)
    monkeypatch.setattr(bench, "assembler", lambda _benchmark, _gcc: "clang")
    monkeypatch.setattr(bench, "tool_version", lambda _tool: "clang 23")
    benchmark = bench.Benchmark("input", tmp_path / "input.ll")
    asms = [tmp_path / f"{index}.s" for index in range(699)]
    for index, asm in enumerate(asms):
        asm.write_text(f"unit {index}\n")
    state = tmp_path / "state"
    cold = bench.assemble(benchmark, asms, tmp_path / "cold", state=state)
    assert len(calls) == 699
    warm = bench.assemble(benchmark, asms, tmp_path / "warm", state=state)
    assert len(calls) == 699
    assert cold[0].stat().st_ino == warm[0].stat().st_ino
    for index in (1, 317, 698):
        asms[index].write_text(f"changed {index}\n")
    changed = bench.assemble(benchmark, asms, tmp_path / "changed", state=state)
    assert len(calls) == 702
    assert calls[-3:] == ["1.s", "317.s", "698.s"]
    assert [obj.name for obj in changed] == [f"unit-{i}.o" for i in range(699)]
    # The unit position is not part of the object content or its key.
    reversed_objects = bench.assemble(
        benchmark, list(reversed(asms)), tmp_path / "reverse", state=state
    )
    assert len(calls) == 702
    assert reversed_objects[-1].read_bytes() == warm[0].read_bytes()
    digest = bench.file_hash(changed[0])
    blob = bench.ArtifactStore(state).path("o", digest)
    blob.write_bytes(b"corruption")
    repaired = bench.assemble(benchmark, asms, tmp_path / "repaired", state=state)
    assert len(calls) == 703
    assert calls[-1] == "0.s"
    assert repaired[0].read_bytes() == b"object:unit 0\n"
    assert blob.read_bytes() == repaired[0].read_bytes()
    assert changed[0].read_bytes() == b"corruption"
    # A missing blob or an unreadable manifest is also a miss.
    blob.unlink()
    bench.assemble(benchmark, asms[:1], tmp_path / "missing", state=state)
    assert len(calls) == 704
    manifest = next(
        path
        for path in (state / "data").glob("*.object")
        if json.loads(path.read_text())["sha256"] == digest
    )
    manifest.write_text("invalid json")
    bench.assemble(benchmark, asms[:1], tmp_path / "bad-manifest", state=state)
    assert len(calls) == 705


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang") or not shutil.which("objdump"),
    reason="needs native Linux clang linker and objdump",
)
@pytest.mark.parametrize("with_file", [False, True])
def test_object_cache_keeps_elf_names_and_code_sizes(
    tmp_path: Path, with_file: bool
) -> None:
    """Local symbols make the linker synthesize STT_FILE from unit-N.o when
    .file is absent. Cache entry names must never reach those symbols."""
    benchmark = bench.Benchmark("input", tmp_path / "input.ll")
    asms = []
    for index, text in enumerate(
        (
            ".globl main\n.type main,@function\nmain:\n call helper\n ret\n"
            ".size main,.-main\n",
            ".globl helper\n.type helper,@function\nhelper:\nlocal_helper:\n"
            " xor %eax,%eax\n ret\n.size helper,.-helper\n",
        )
    ):
        asm = tmp_path / f"original-{index}.s"
        asm.write_text(
            (f'.file "source-{index}.ll"\n' if with_file else "")
            + ".text\n"
            + text
            + '.section .note.GNU-stack,"",@progbits\n'
        )
        asms.append(asm)
    state = tmp_path / "state"
    plain = bench.link(benchmark, asms)
    plain_bytes = plain.read_bytes()
    sizes = bench.object_code_sizes(benchmark, asms, plain)
    identity = bench.executable_identity(plain)
    # Fill object entries, then miss only the image by retaining relocations.
    cached = bench.link(benchmark, asms, state=state)
    assert cached.read_bytes() == plain_bytes
    assert bench.executable_identity(cached) == identity
    relocated = bench.link(benchmark, asms, relocations=True, state=state)
    relocated_bytes = relocated.read_bytes()
    raw_relocated = bench.link(benchmark, asms, relocations=True)
    assert relocated_bytes == raw_relocated.read_bytes()
    # A cached image has no objects. Its code-size miss restores object pins.
    warm = bench.link(benchmark, asms, state=state)
    assert not warm.with_name(warm.name + ".objects").exists()
    assert bench.object_code_sizes(benchmark, asms, warm, state=state) == sizes
    assert bench.object_code_sizes(
        benchmark, asms, warm, padding=True, state=state
    ) == bench.object_code_sizes(benchmark, asms, plain, padding=True)
    assert bench.run([str(warm)]).returncode == 0
    symbols = bench.checked_run(["objdump", "-t", str(warm)])
    assert ("source-1.ll" if with_file else "unit-1.o") in symbols
    assert ".tmp-" not in symbols


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang") or not shutil.which("objdump"),
    reason="needs native Linux clang linker and objdump",
)
def test_workloads_sharing_assembly_link_once(tmp_path: Path) -> None:
    """Workloads of one program link one image: the run links each distinct
    one before the workloads, which then all hit, side by side."""
    source = tmp_path / "src" / "source.c"
    source.parent.mkdir()
    source.write_text("int main(void) { return 0; }\n")
    original = tmp_path / "original.s"
    bench.checked_run(["clang", "-O1", "-S", "-o", str(original), str(source)])
    other = tmp_path / "other.s"
    other.write_text(original.read_text() + "\t.data\nextra:\n\t.long 1\n")
    state = tmp_path / "state"
    programs = []
    for config, assembly in (("llpc", original), ("llc", other)):
        for index in range(4):
            asm = tmp_path / config / f"workload-{index}" / "input.s"
            asm.parent.mkdir(parents=True)
            shutil.copyfile(assembly, asm)
            programs.append((bench.Benchmark(f"program/{index}", source), [asm], False))
    uses = bench.CACHE_USES.copy()

    def links(hit: bool) -> int:
        return bench.CACHE_USES["link", hit] - uses["link", hit]

    missing = bench.distinct_links(programs, state)
    assert [asms[0].parent.parent.name for _, asms, _ in missing] == ["llpc", "llc"]
    for task in missing:
        bench.link_distinct(task, state, code_padding=False)
    assert (links(True), links(False)) == (0, 2)
    assert bench.distinct_links(programs, state) == []
    with ThreadPoolExecutor(8) as pool:
        exes = list(
            pool.map(
                lambda program: bench.link(program[0], program[1], state=state),
                programs,
            )
        )
    assert (links(True), links(False)) == (8, 2)
    assert len({exe.stat().st_ino for exe in exes}) == 2
    # The code sizes of --code-bytes came with the link, before its hits
    # removed the objects.
    code = bench.CACHE_USES["code_sizes", False]
    bench.object_code_sizes(programs[0][0], programs[0][1], exes[0], state=state)
    assert bench.CACHE_USES["code_sizes", False] == code


def test_self_rpath_is_dropped_from_linker_flags() -> None:
    environment = {
        "out": "/home/user/checkout/outputs/out",
        "NIX_LDFLAGS": "-rpath /home/user/checkout/outputs/out/lib  -L/nix/store/x/lib",
        "NIX_LDFLAGS_FOR_TARGET": "-rpath /nix/store/y/lib -L/nix/store/y/lib",
        "PATH": "/bin",
    }
    normalized = bench.without_self_rpath(environment)
    assert normalized["NIX_LDFLAGS"] == "-L/nix/store/x/lib"
    # Library directories of the store stay: they choose the libraries.
    assert normalized["NIX_LDFLAGS_FOR_TARGET"] == environment["NIX_LDFLAGS_FOR_TARGET"]
    assert normalized["PATH"] == "/bin"
    assert bench.without_self_rpath({"PATH": "/bin"}) == {"PATH": "/bin"}


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang"),
    reason="needs native Linux clang linker",
)
def test_link_is_independent_of_the_nix_shell_checkout(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """A Nix shell opened in another checkout links the same assembly to the
    same executable: its `-rpath $out/lib` names that checkout."""
    source = tmp_path / "source.c"
    source.write_text("int main(void) { return 0; }\n")
    original = tmp_path / "original.s"
    bench.checked_run(["clang", "-S", "-o", str(original), str(source)])
    text = "\n".join(
        line
        for line in original.read_text().splitlines()
        if not line.lstrip().startswith(".file")
    )
    benchmark = bench.Benchmark("input", source)
    # The shell decides whether Nix's linker wrapper takes the rpath: it
    # reads `NIX_LDFLAGS` only for the roles its markers name, and under
    # `NIX_ENFORCE_PURITY=1` drops an rpath outside the store. A nix-shell
    # sets the host role's markers, a `nix develop` from a clean environment
    # none. The test sets them itself, so the wrapper takes it in any shell.
    base = {
        name: value
        for name, value in bench.CLANG_ENV.items()
        if not name.startswith(
            (
                "NIX_LDFLAGS",
                "NIX_BINTOOLS_WRAPPER_TARGET_",
                "NIX_CC_WRAPPER_TARGET_",
                "NIX_ENFORCE_PURITY",
            )
        )
    }
    clang = shutil.which("clang", path=base.get("PATH"))
    wrapper = Path(clang).resolve() if clang is not None else None
    nix_wrapper = wrapper is not None and (wrapper.parents[1] / "nix-support").is_dir()
    if nix_wrapper:
        assert wrapper is not None
        # The wrapper's variables end in its target, as in
        # `NIX_BINTOOLS_WRAPPER_FLAGS_SET_x86_64_unknown_linux_gnu`.
        suffix = re.search(
            r"NIX_BINTOOLS_WRAPPER_FLAGS_SET_(\w+)", wrapper.read_text(errors="replace")
        )
        assert suffix is not None, f"{wrapper}: no Nix bintools wrapper variables"
        for role in ("BINTOOLS", "CC"):
            base[f"NIX_{role}_WRAPPER_TARGET_HOST_{suffix[1]}"] = "1"
    hashes: dict[bool, list[str]] = {True: [], False: []}
    for normalize in (True, False):
        for checkout in ("/home/user/one", "/home/user/other-checkout"):
            out = f"{checkout}/outputs/out"
            environment = {**base, "out": out, "NIX_LDFLAGS": f"-rpath {out}/lib"}
            if normalize:
                environment = bench.without_self_rpath(environment)
            monkeypatch.setattr(bench, "CLANG_ENV", environment)
            asm = tmp_path / f"{normalize}{checkout.replace('/', '_')}" / "input.s"
            asm.parent.mkdir()
            asm.write_text(text + "\n")
            hashes[normalize].append(bench.file_hash(bench.link(benchmark, [asm])))
    assert hashes[True][0] == hashes[True][1]
    if nix_wrapper:
        # Nix's linker wrapper reads the flags: without the normalization the
        # checkout shows in the executable.
        assert hashes[False][0] != hashes[False][1]


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang") or not shutil.which("llc"),
    reason="needs native Linux clang linker and llc",
)
def test_executable_identity_follows_code_not_paths(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The same IR built in two directories, from shells opened in two
    checkouts, with different `.comment` contents, gives one key; different
    code gives another."""
    benchmark = bench.Benchmark("input", tmp_path / "input.ll")

    def build(directory: str, returned: int) -> Path:
        work = tmp_path / directory
        work.mkdir()
        ll = work / "input.ll"
        ll.write_text(f"define i32 @main() {{\n  ret i32 {returned}\n}}\n")
        asm = work / "input.s"
        bench.checked_run(["llc", "-O3", "-o", str(asm), str(ll)])
        with asm.open("a") as file:
            file.write(f'\t.ident\t"built in {directory}"\n')
        out = f"/home/user/{directory}/outputs/out"
        flags = bench.CLANG_ENV.get("NIX_LDFLAGS", "")
        environment = {**bench.CLANG_ENV, "out": out}
        environment["NIX_LDFLAGS"] = f"-rpath {out}/lib {flags}"
        monkeypatch.setattr(bench, "CLANG_ENV", bench.without_self_rpath(environment))
        return bench.link(benchmark, [asm])

    first, second = build("one", 0), build("another-checkout", 0)
    assert bench.file_hash(first) != bench.file_hash(second)
    assert bench.executable_identity(first) == bench.executable_identity(second)
    assert bench.executable_identity(build("changed", 1)) != bench.executable_identity(
        first
    )
    text = tmp_path / "text"
    text.write_text("not an executable")
    assert bench.executable_identity(text) == "file:" + bench.file_hash(text)


def test_keys_ignore_the_session_and_checkout(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """Shells of different checkouts and sessions share compiled assembly:
    the keys hash only what configures the compilers."""
    session = {
        "PATH": "/nix/store/a/bin",
        "NIX_CFLAGS_COMPILE": "-isystem /nix/store/b/include",
        "NIX_LDFLAGS": "-L/nix/store/c/lib",
        "PYTHONHASHSEED": "0",
    }
    tools = bench.tool_environment(
        {**session, "TMPDIR": "/run/shell-1", "PWD": "/one", "TERM": "x"}
    )
    assert tools == session
    ll = tmp_path / "input.ll"
    ll.write_text("IR")
    monkeypatch.setattr(bench, "tool_version", lambda tool: {"version": tool})
    keys = []
    for shell in ("/run/shell-1", "/run/shell-2"):
        monkeypatch.setattr(
            bench, "CLANG_ENV", {**session, "TMPDIR": shell, "SESSION_ID": shell}
        )
        keys.append(bench.assembly_key(bench.Config("llc", "llc"), ll))
    assert keys[0] == keys[1]
    # llc reads neither PATH (the key names it by its resolved path) nor the
    # Nix wrapper's flags; LLVM's own variables count.
    monkeypatch.setattr(
        bench, "CLANG_ENV", {**session, "NIX_LDFLAGS": "-L/other", "PATH": "/x"}
    )
    assert bench.assembly_key(bench.Config("llc", "llc"), ll) == keys[0]
    monkeypatch.setattr(bench, "CLANG_ENV", {**session, "LLVM_OPTION": "1"})
    assert bench.assembly_key(bench.Config("llc", "llc"), ll) != keys[0]


def test_benchmarks_run_in_a_fixed_environment(tmp_path: Path) -> None:
    """Only PATH comes from the shell. Like lit, no locale variable passes:
    the programs run in the C locale, which every C library has. HOME is
    no directory and the time zone the same everywhere."""
    environment = bench.benchmark_environment(
        {
            "PATH": "/bin",
            "HOME": "/home/user",
            "USER": "user",
            "TZ": "America/Los_Angeles",
            "LANG": "en_US.UTF-8",
            "LC_TIME": "C",
            "LOCALE_ARCHIVE": "/x",
            "TMPDIR": "/x",
            "PWD": "/y",
        }
    )
    assert environment == {"PATH": "/bin", "HOME": "/dev/null", "TZ": "UTC"}
    script = tmp_path / "env.sh"
    script.write_text("#!/bin/sh\nenv | sort\n")
    script.chmod(0o755)
    benchmark = bench.Benchmark("input", script)
    result = bench.run_with_input(benchmark, [str(script)], capture=True)
    shown = dict(
        line.split("=", 1) for line in result.stdout.splitlines() if "=" in line
    )
    # The shell adds its own PWD, SHLVL and _, as for any program it starts.
    for name in ("PWD", "SHLVL", "_", "OLDPWD"):
        shown.pop(name, None)
    assert shown == bench.BENCHMARK_ENV


def test_runtime_key_names_the_directory_not_its_path(tmp_path: Path) -> None:
    """The same local program in two checkouts has one runtime key."""
    keys = []
    for checkout in ("one", "two"):
        source = tmp_path / checkout / "inputs"
        source.mkdir(parents=True)
        ll = source / "input.ll"
        ll.write_text("IR")
        (source / "data").write_text("data")
        state = tmp_path / checkout / "state"
        state.mkdir()
        exe = state / "exe"
        exe.write_text("binary")
        keys.append(bench.runtime_key(bench.Benchmark("input", ll), exe, state))
    assert keys[0] == keys[1]


def test_run_limit_scales_with_load_and_reference(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    benchmark = bench.Benchmark("input", tmp_path / "input.ll")
    monkeypatch.setattr(bench, "load_factor", lambda: (1.0, 2.0, 16))
    assert bench.run_limit(benchmark) == bench.RUN_TIMEOUT
    benchmark.reference_seconds = 30.0
    assert bench.run_limit(benchmark) == 300.0
    monkeypatch.setattr(bench, "load_factor", lambda: (3.0, 48.0, 16))
    assert bench.run_limit(benchmark) == 900.0
    monkeypatch.undo()
    monkeypatch.setattr(bench.os, "getloadavg", lambda: (1000.0, 0.0, 0.0))
    assert bench.load_factor()[0] == bench.TIMEOUT_LOAD_CAP


def test_timeout_under_load_is_no_wrong_result(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    script = tmp_path / "slow.sh"
    script.write_text("#!/bin/sh\nsleep 5\n")
    script.chmod(0o755)
    benchmark = bench.Benchmark("slow", script)
    monkeypatch.setattr(bench, "RUN_TIMEOUT", 0.2)
    monkeypatch.setattr(bench.os, "getloadavg", lambda: (40.0, 0.0, 0.0))
    monkeypatch.setattr(bench.os, "cpu_count", lambda: 16)
    with pytest.raises(bench.RunTimeoutError, match="timeout under load") as caught:
        bench.execute(benchmark, script)
    assert "load average 40.0 on 16 CPUs" in str(caught.value)
    assert "not a wrong result" in str(caught.value)
    assert benchmark.reference_seconds is None
    monkeypatch.setattr(bench.os, "getloadavg", lambda: (1.0, 0.0, 0.0))
    with pytest.raises(bench.RunTimeoutError, match=r"^timeout:"):
        bench.execute(benchmark, script)


def test_tool_output_that_is_not_utf8_is_replaced() -> None:
    command = [
        sys.executable,
        "-c",
        "import sys; sys.stderr.buffer.write(b'got \\x93\\n')",
    ]
    result = bench.run(command)
    assert result.stderr == "got �\n"


def test_multisource_output_is_a_file_programs_seek_in(tmp_path: Path) -> None:
    # ALAC writes its header, the data, and seeks back to fill in the sizes,
    # as it can in the file the suite's timeit gives it.
    code = (
        "import os, sys; out = sys.stdout.buffer; out.write(b'size=?? data'); "
        "out.flush(); os.lseek(1, 5, os.SEEK_SET); os.write(1, b'12')"
    )
    source = tmp_path / "main.c"
    benchmark = bench.Benchmark(
        "seeks",
        source,
        args=("-c", code),
        multi_units=(bench.Unit(source, ()),),
        workdir=tmp_path,
    )
    assert bench.execute(benchmark, Path(sys.executable)) == "size=12 dataexit 0\n"


def test_process_profile_manifest_keeps_images_separate(tmp_path: Path) -> None:
    exe = tmp_path / "program"
    exe.write_bytes(b"binary")
    manifest = tmp_path / "program.callgrind"
    parts = []
    for name, image, count in (
        ("parent", str(exe), 3),
        ("child", str(exe), 7),
        ("exec", "/bin/helper", 999),
    ):
        part = tmp_path / name
        part.write_text(
            f"cmd: {image}\npositions: instr\nevents: Ir\nob={image}\n0x1000 {count}\n",
            encoding="utf-8",
        )
        parts.append({"file": name})
    manifest.write_text(
        json.dumps({"executable": str(exe), "profiles": parts}), encoding="utf-8"
    )
    assert bench.callgrind_instruction_counts(manifest, exe) == {0x1000: 10}
    old = bench.profile_identity(manifest)
    (tmp_path / "child").write_text("changed", encoding="utf-8")
    assert bench.profile_identity(manifest) != old


@pytest.mark.skipif(
    sys.platform != "linux"
    or not shutil.which("clang")
    or not shutil.which("valgrind"),
    reason="requires Linux, clang and callgrind",
)
def test_callgrind_fork_exec_thread_known_work(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    if platform.machine() not in ("x86_64", "AMD64"):
        pytest.skip("the fixture and client requests use x86-64 instructions")
    exe = tmp_path / "program"
    compiled = subprocess.run(
        [
            shutil.which("clang") or "clang",
            "-O1",
            "-no-pie",
            "-pthread",
            "-Wno-unused-command-line-argument",
            str(ROOT / "test/unit/inputs/bench_processes.ll"),
            "-o",
            str(exe),
        ],
        capture_output=True,
        text=True,
        env=bench.CLANG_ENV,
    )
    assert compiled.returncode == 0, compiled.stderr
    monkeypatch.setattr(
        bench,
        "CALLGRIND_OPTIONS",
        [
            *bench.CALLGRIND_OPTIONS,
            "--toggle-collect=known_work",
        ],
    )
    source = tmp_path / "source.ll"
    source.write_text("IR", encoding="utf-8")
    benchmark = bench.Benchmark("known-work", source)
    state = tmp_path / "state"
    count = bench.cached_callgrind(benchmark, exe, state)
    assert count == 20  # Five calls of exactly three nops and one ret.
    profile = exe.with_name("program.callgrind")
    manifest = json.loads(profile.read_text(encoding="utf-8"))
    assert sorted(part["Ir"] for part in manifest["profiles"]) == [0, 4, 4, 4, 8]
    assert len({part["pid"] for part in manifest["profiles"]}) == 2
    assert len({part["image"] for part in manifest["profiles"]}) == 4
    assert sum(bench.callgrind_instruction_counts(profile, exe).values()) == 20
    assert sum(row[2] for row in bench.instruction_rows(profile, exe)) == 20
    # An identical run reuses both the profile manifest and its raw segments.
    monkeypatch.setattr(bench, "collect_callgrind", _unexpected_profile_run)
    assert bench.cached_callgrind(benchmark, exe, state) == 20
    # A non-forking invocation never loads the helper and keeps its old count.
    monkeypatch.undo()
    monkeypatch.setattr(
        bench,
        "CALLGRIND_OPTIONS",
        [
            *bench.CALLGRIND_OPTIONS,
            "--toggle-collect=known_work",
        ],
    )
    monkeypatch.setattr(bench, "build_callgrind_helper", _unexpected_helper_build)
    benchmark.args = ("child",)
    raw = tmp_path / "single.callgrind"
    assert bench.callgrind(benchmark, exe, raw) == 4
    assert not raw.read_text(encoding="utf-8").startswith("{")


def _unexpected_profile_run(*_args: object, **_kwargs: object) -> None:
    raise AssertionError("profile should have been cached")


def _unexpected_helper_build(_out: Path) -> None:
    raise AssertionError("single-process runs must not load the helper")


def test_cpu_selection_checks_siblings_and_launch_affinity(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(bench.os, "sched_getaffinity", lambda _pid: {4, 5, 6, 7})
    monkeypatch.setattr(
        bench, "_cpu_list", lambda pmu: [0, 1, 4, 5, 6, 7] if pmu == "cpu_core" else [8]
    )
    monkeypatch.setattr(
        bench, "siblings", lambda cpu: [cpu + 1] if cpu % 2 == 0 else [cpu - 1]
    )
    monkeypatch.setattr(
        bench, "cpu_activity", lambda _cpus: {4: 0.0, 5: 0.8, 6: 0.01, 7: 0.0}
    )
    assert bench.pick_cpu("p", None) == (6, "cpu_core")
    with pytest.raises(SystemExit):
        bench.pick_cpu("e", None)
    assert bench.pick_cpu("any", None) == (None, "")


def test_cpu_selection_nonhybrid_and_busy_warning(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    monkeypatch.setattr(bench.os, "sched_getaffinity", lambda _pid: {0, 1, 2})
    monkeypatch.setattr(bench, "_cpu_list", lambda _pmu: [])
    monkeypatch.setattr(bench, "siblings", lambda _cpu: [])
    monkeypatch.setattr(bench, "cpu_activity", lambda _cpus: {0: 0.5, 1: 0.8, 2: 0.2})
    assert bench.pick_cpu("p", None) == (2, "")
    assert "no idle P core" in capsys.readouterr().err
    with pytest.raises(SystemExit):
        bench.pick_cpu("e", None)
    with pytest.raises(SystemExit):
        bench.pick_cpu("p", -1)


def test_perf_controller_affinity_is_restored_after_failure(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(bench.os, "sched_getaffinity", lambda _pid: {4, 5, 6, 7})
    monkeypatch.setattr(bench, "siblings", lambda _cpu: [5])
    changes: list[set[int]] = []
    monkeypatch.setattr(
        bench.os, "sched_setaffinity", lambda _pid, cpus: changes.append(cpus)
    )
    with pytest.raises(RuntimeError, match="failure"), bench.reserve_perf_core(4):
        assert changes == [{6, 7}]
        raise RuntimeError("failure")
    assert changes == [{6, 7}, {4, 5, 6, 7}]
    assert "SMT siblings [5]" in bench.describe_perf_cpu(4, "cpu_core")


def test_perf_controller_warns_if_no_other_core_is_allowed(
    monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    monkeypatch.setattr(bench.os, "sched_getaffinity", lambda _pid: {4, 5})
    monkeypatch.setattr(bench, "siblings", lambda _cpu: [5])
    changes: list[set[int]] = []
    monkeypatch.setattr(
        bench.os, "sched_setaffinity", lambda _pid, cpus: changes.append(cpus)
    )
    with bench.reserve_perf_core(4):
        assert not changes
    assert "broaden taskset" in capsys.readouterr().err
    with bench.reserve_perf_core(None):
        assert not changes


@pytest.mark.parametrize("no_run", [False, True])
def test_empty_perf_events_imply_instruction_profiling(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, no_run: bool
) -> None:
    monkeypatch.setattr(
        sys,
        "argv",
        ["bench.py", "--state", str(tmp_path), "-e", ""]
        + (["--no-run"] if no_run else []),
    )
    captured: list[Namespace] = []
    monkeypatch.setattr(bench, "run_benchmarks", captured.append)
    bench.main()
    assert len(captured) == 1
    assert captured[0].callgrind == (not no_run)
    assert captured[0].events == ()
    assert captured[0].profiler == "dynamorio"


def test_include_padding_needs_code_bytes(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    captured: list[Namespace] = []
    monkeypatch.setattr(bench, "run_benchmarks", captured.append)
    argv = ["bench.py", "--state", str(tmp_path), "--include-padding"]
    monkeypatch.setattr(sys, "argv", argv)
    with pytest.raises(SystemExit, match="--include-padding needs --code-bytes"):
        bench.main()
    monkeypatch.setattr(sys, "argv", [*argv, "--code-bytes"])
    bench.main()
    assert captured[0].include_padding and captured[0].callgrind


@pytest.mark.parametrize("profiler", [None, "dynamorio", "callgrind", "bolt"])
@pytest.mark.parametrize(
    "option",
    [
        "--profile",
        "--callgrind",
        "--profile-summary",
        "--callgrind-summary",
        "--instruction-db",
    ],
)
def test_profiler_selection_and_aliases(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    profiler: str | None,
    option: str,
) -> None:
    argv = ["bench.py", "--state", str(tmp_path), option]
    if option == "--instruction-db":
        argv.append(str(tmp_path / "counts.duckdb"))
    if profiler:
        argv.extend(["--profiler", profiler])
    monkeypatch.setattr(sys, "argv", argv)
    monkeypatch.setattr(bench, "import_duckdb", lambda: None)
    captured: list[Namespace] = []
    monkeypatch.setattr(bench, "run_benchmarks", captured.append)
    bench.main()
    assert captured[0].callgrind
    assert captured[0].profiler == (profiler or "dynamorio")
    assert captured[0].callgrind_summary == option.endswith("-summary")


@pytest.mark.parametrize("padding", [False, True])
@pytest.mark.parametrize(
    "profiler", ["callgrind", "dynamorio", "bolt", "rejected", "setup"]
)
def test_untimed_inputs_are_instruction_profiled(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    profiler: str,
    padding: bool,
) -> None:
    source = tmp_path / "untimed.ll"
    source.write_text("IR", encoding="utf-8")
    benchmark = bench.Benchmark("untimed", source, untimed="too short")
    monkeypatch.setattr(bench, "select", lambda *_args: [benchmark])
    monkeypatch.setattr(bench, "prepare_benchmark", lambda *_args: None)
    monkeypatch.setattr(
        bench, "prepare_ir", lambda *_args, **_options: {"untimed": [source]}
    )
    monkeypatch.setattr(bench, "assembly", lambda *_args: tmp_path / "p.s")
    monkeypatch.setattr(
        bench,
        "measure",
        lambda *_args: (
            bench.Result(
                "untimed", "llc", code_size=_sized(main=(1, 1)), code_padding=padding
            ),
            "exit 0\n",
            [],
        ),
    )
    selected = profiler if profiler in ("callgrind", "bolt") else "dynamorio"
    profile = tmp_path / f"p.{selected}"
    profile.write_text(
        "pid: 1\nevents: Ir\nsummary: 10\n"
        if selected == "callgrind"
        else json.dumps({"profiles": [{"Ir": 10}]}),
        encoding="utf-8",
    )
    monkeypatch.setattr(bench, "cached_callgrind", lambda *_args: 10)
    monkeypatch.setattr(bench, "cached_dynamorio", lambda *_args: 10)
    monkeypatch.setattr(bench, "cached_bolt", lambda *_args, **_options: (10, {}))
    monkeypatch.setattr(bench.dynamorio, "setup", lambda _state: None)
    if profiler == "rejected":
        monkeypatch.setattr(bench, "cached_dynamorio", _rejected_dynamorio)
    if profiler == "setup":
        monkeypatch.setattr(bench.dynamorio, "setup", _rejected_dynamorio)
    rows = tmp_path / "cached-rows.csv"
    (tmp_path / "p.instructions.csv").symlink_to(rows)
    # The padding, a 2-byte nop that ran twice, counts with --include-padding.
    rows.write_text(
        "main,4096,10,,ret,,ret,,,1\nmain,4097,2,,nop,,nop,,,2\n", encoding="utf-8"
    )
    monkeypatch.setattr(bench, "cached_instruction_rows", lambda *_args: rows)
    monkeypatch.setattr(bench, "pick_cpu", _unexpected_profile_run)
    monkeypatch.setattr(bench, "distinct_assembly", lambda *_args: [])
    args = Namespace(
        benchmarks=[str(source)],
        suite=tmp_path,
        set=None,
        code_size="all",
        config=["llc"],
        core="p",
        cpu=None,
        no_run=False,
        all_offsets=False,
        offsets=1,
        repeat=1,
        build=tmp_path / "state",
        march="",
        build_jobs=1,
        profile_jobs=1,
        remote_jobs=1,
        work_name="work",
        events=(),
        callgrind=True,
        callgrind_summary=True,
        summary_top=1,
        profiler=selected,
        instruction_db=None,
        code_bytes=True,
        html=tmp_path / "report.html",
        json=tmp_path / "report.json",
    )
    if profiler in ("rejected", "setup"):
        with pytest.raises(SystemExit):
            bench.run_benchmarks(args)
        result = json.loads(args.json.read_text(encoding="utf-8"))["results"][0]
        assert result["status"] == ("SETUP" if profiler == "setup" else "DYNAMORIO")
        assert "--profiler callgrind" in result["detail"]
        assert "syscall=clone3(435) flags=0x4100" in result["detail"]
        assert "Ir" not in result["counters"]
        assert not (tmp_path / "p.profile").exists()
        events = _status_events(args)
        assert ("profiling", "failed") in {(e["phase"], e["event"]) for e in events}
        return
    bench.run_benchmarks(args)
    result = json.loads(args.json.read_text(encoding="utf-8"))["results"][0]
    assert result["counters"] == {"Ir": 10}
    # Progress: events per job, the suite line and the final status on
    # stderr, and no per-program lines any more.
    events = _status_events(args)
    assert [(e["event"], e["phase"]) for e in events if e["event"] != "queued"] == [
        ("started", "program-build"),
        ("finished", "program-build"),
        ("started", "link-check"),
        ("finished", "link-check"),
        ("started", "profiling"),
        ("finished", "profiling"),
        ("suite", None),
        ("summary", None),
    ]
    captured = capsys.readouterr()
    err = captured.err
    assert "suite name=ll workloads=1 units=1 " in err
    assert "status final elapsed=" in err
    assert "status remaining build=0 profile=0 timing=0 failures=0" in err
    assert f"untimed [llc] {selected}" not in err
    assert "  untimed [llc]" not in err
    if selected != "bolt":
        assert result["profiles"][0]["Ir"] == 10
        assert (tmp_path / "p.profile").resolve() == profile
    assert result["profiler"] == selected
    assert result["instruction_summary"][0]["instructions"] == 12
    executed, executed_bytes = (12, 14) if padding else (10, 10)
    assert result["code_size"] == {
        "main": {
            "insts": 1,
            "bytes": 1,
            "executed": executed,
            "executed_bytes": executed_bytes,
        }
    }
    assert result["code_padding"] == padding
    output = captured.out
    assert "status" not in output
    what = "with" if padding else "without"
    assert f"code size {what} alignment padding (executed: {selected};" in output
    assert f"executed bytes  llc\nuntimed          {executed_bytes}\n" in output
    assert f"Ir ({selected}" in output
    assert f"{selected} executed instructions" in output
    text = args.html.read_text(encoding="utf-8")
    # Untimed, the workload keeps its Ir and its code sizes.
    assert '"c0_Ir": 10' in text
    assert f'"c0_executed_bytes": {executed_bytes}' in text
    assert f"Sizes are the code size {what} alignment padding." in text


def _rejected_dynamorio(*_args: object) -> None:
    raise RuntimeError(
        "DynamoRIO: unsupported process policy; pid=123 image=/"
        + "long-runtime-directory/" * 12
        + "program syscall=clone3(435) flags=0x4100"
    )


def test_exec_announcement_does_not_hide_a_missing_fork_reset(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(
        bench, "build_callgrind_helper", lambda _out: tmp_path / "helper.so"
    )

    def collect(
        _benchmark: bench.Benchmark,
        _exe: Path,
        directory: Path,
        _returncode: int,
        _helper: Path,
    ) -> tuple[list[Path], str]:
        directory.mkdir()
        profiles = []
        for pid in (10, 20):
            profile = directory / f"profile.{pid}.0"
            profile.write_text(
                f"pid: {pid}\nevents: Ir\nsummary: 100\n", encoding="utf-8"
            )
            profiles.append(profile)
        return profiles, "==10== Command: parent\n==20== Command: exec-child\n"

    monkeypatch.setattr(bench, "collect_callgrind", collect)
    benchmark = bench.Benchmark(
        "fork-exec", tmp_path / "source.ll", profile_processes=True
    )
    out = tmp_path / "program.callgrind"
    with pytest.raises(RuntimeError, match="fork bypassed pthread_atfork"):
        bench.callgrind(benchmark, tmp_path / "program", out)
    assert not out.exists()


def test_exit_status_only_ignores_output(tmp_path: Path) -> None:
    """A program built with NO_REFERENCE_OUTPUT, whose test has no VERIFY
    line, passes on its exit status, as in the suite."""
    benchmark = bench.Benchmark("7zip", tmp_path, exit_status_only=True)
    assert (
        bench.check_output(benchmark, "speed 717\nexit 0\n", "speed 713\nexit 0\n")
        is None
    )
    assert bench.check_output(benchmark, "exit 0\n", None) is None
    assert bench.check_output(benchmark, "speed 717\nexit 2\n", None) == "exit status 2"


def test_callgrind_jump_associations() -> None:
    profile = Path(__file__).parent / "inputs" / "jumps.callgrind"
    costs = bench.callgrind_instruction_data(profile, Path("/fixture/program"))
    assert costs[0x1142].count == 5
    assert (costs[0x1142].taken, costs[0x1142].fallthrough) == (4, 1)
    assert sum(cost.count for cost in costs.values()) == 13
    assert (
        bench.callgrind_instruction_counts(profile, Path("/fixture/program"))[0x1142]
        == 5
    )


def test_callgrind_documented_jump_spelling(tmp_path: Path) -> None:
    profile = tmp_path / "profile"
    profile.write_text(
        "cmd: /program\npositions: instr\nevents: Ir\nob=/program\n"
        "0x10 7\njcnd=7 3 0x20\n*\n+2 4\n"
    )
    costs = bench.callgrind_instruction_data(profile, Path("/program"))
    assert (costs[16].count, costs[16].taken, costs[16].fallthrough) == (7, 3, 4)
    assert costs[18].count == 4


@pytest.mark.skipif(
    platform.system() != "Linux"
    or platform.machine() != "x86_64"
    or not all(shutil.which(tool) for tool in ("clang", "llc", "valgrind", "objdump")),
    reason="requires x86-64 Linux, clang, llc, valgrind and objdump",
)
def test_callgrind_live_conditional_counts(tmp_path: Path) -> None:
    source = ROOT / "test/unit/inputs/bench_jumps.ll"
    assembly, exe, profile = (
        tmp_path / name for name in ("program.s", "program", "profile")
    )
    compiled = bench.run(["llc", "-O3", str(source), "-o", str(assembly)])
    assert compiled.returncode == 0, compiled.stderr
    linked = bench.run(["clang", "-w", str(assembly), "-o", str(exe)])
    assert linked.returncode == 0, linked.stderr
    collected, _ = bench.collect_callgrind(
        bench.Benchmark("jumps", source), exe, tmp_path / "profiles", 0
    )
    shutil.copyfile(collected[0], profile)
    rows = bench.cached_instruction_rows(profile, exe, tmp_path / "state")
    functions = bench.asm_summary.summarize(
        bench.asm_summary.read_instruction_rows(rows)
    )
    counts = functions["countdown"].counts
    assert counts["conditional"] == 6
    assert counts["conditional_taken"] == 4
    assert counts["conditional_fallthrough"] == 2
    assert counts["conditional_unrecorded"] == 0
    assert functions["main"].insts > 0
    result = bench.Result(
        "loop",
        "llc",
        instruction_summary=bench.asm_summary.summary_rows(
            {"countdown": functions["countdown"]}
        ),
    )
    html = tmp_path / "report.html"
    # The page has no table of instruction classes, and one configuration
    # gives it no ratios.
    bench.write_html_report(html, [result], [bench.Config("llc", "llc")], (), set())
    assert "conditional_taken" not in html.read_text()
    assert '"benchmark": "loop"' in html.read_text()


@pytest.mark.skipif(
    platform.system() != "Linux"
    or platform.machine() != "x86_64"
    or not all(
        shutil.which(tool) for tool in ("clang", "llc", "objdump", bench.bolt_tool())
    ),
    reason="requires x86-64 Linux, clang, llc, objdump and llvm-bolt (LLVM_BOLT)",
)
def test_bolt_live_conditional_counts(tmp_path: Path) -> None:
    source = tmp_path / "src" / "jumps.ll"
    source.parent.mkdir()
    shutil.copyfile(ROOT / "test/unit/inputs/bench_jumps.ll", source)
    assembly = tmp_path / "program.s"
    compiled = bench.run(
        ["llc", "-O3", "-relocation-model=pic", str(source), "-o", str(assembly)]
    )
    assert compiled.returncode == 0, compiled.stderr
    benchmark = bench.Benchmark("jumps", source)
    exe = bench.link(benchmark, [assembly])
    count, uncovered = bench.cached_bolt(benchmark, exe, [assembly], tmp_path / "state")
    rows = exe.with_name(exe.name + ".instructions.csv")
    functions = bench.asm_summary.summarize(
        bench.asm_summary.read_instruction_rows(rows)
    )
    counts = functions["countdown"].counts
    # The same as callgrind's (test_callgrind_live_conditional_counts).
    assert counts["conditional"] == 6
    assert counts["conditional_taken"] == 4
    assert counts["conditional_fallthrough"] == 2
    assert counts["conditional_unrecorded"] == 0
    assert functions["main"].insts > 0
    assert count == sum(f.insts for f in functions.values())
    # crt's register_tm_clones ends in an indirect tail call BOLT rejects.
    assert "countdown" not in uncovered and "main" not in uncovered
    # The instrumented program is gone; the second call reuses the profile.
    assert not exe.with_name(exe.name + ".bolt").exists()
    assert bench.cached_bolt(benchmark, exe, [assembly], tmp_path / "state") == (
        count,
        uncovered,
    )


@pytest.mark.skipif(
    sys.platform != "linux" or not shutil.which("clang") or not shutil.which("llc"),
    reason="needs native Linux clang linker and llc",
)
def test_loaded_identity_names_dynamic_symbol_sections(tmp_path: Path) -> None:
    """The link with relocations keeps each object's empty `.note.GNU-stack`,
    which moves `.text` to another section index, and with it a defined
    dynamic symbol's; the loaded identity is the same."""
    asms = []
    for name in ("bench_jumps", "bench_dynamic_symbol"):
        asm = tmp_path / f"{name}.s"
        source = ROOT / "test/unit/inputs" / f"{name}.ll"
        bench.checked_run(["llc", "-O3", "-o", str(asm), str(source)])
        asms.append(asm)
    benchmark = bench.Benchmark("dynamic", tmp_path / "bench_jumps.ll")
    exe = bench.link(benchmark, asms)
    relocs = bench.link(benchmark, asms, relocations=True)
    dynamic = bench.checked_run(["readelf", "--dyn-syms", "-W", str(exe)])
    moved = bench.checked_run(["readelf", "--dyn-syms", "-W", str(relocs)])
    assert "getopt_long_only" in dynamic and dynamic != moved
    assert bench.loaded_identity(exe) == bench.loaded_identity(relocs)


def test_instruction_db_migrates_old_syntax(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    duckdb = pytest.importorskip("duckdb", exc_type=ImportError)
    profile, exe = _profiled_program(tmp_path, monkeypatch)
    rows = bench.cached_instruction_rows(profile, exe, tmp_path / "state")
    database = tmp_path / "old.duckdb"
    with duckdb.connect(str(database)) as connection:
        connection.execute(bench.INSTRUCTION_DB_SCHEMA)
        connection.execute(
            "insert into instructions values (0,'old',0,1,'','mov','eax,ebx','mov')"
        )
    bench.write_instruction_db(
        database,
        [
            bench.ProfiledProgram(
                "fib", bench.Config("llc", "llc"), exe, rows, "callgrind"
            )
        ],
        "bench.py",
        None,
        "native",
        {},
    )
    with duckdb.connect(str(database), read_only=True) as connection:
        assert connection.execute(
            "select syntax, count(*) from instructions group by syntax order by syntax"
        ).fetchall() == [("att", 3), ("intel", 1)]
        assert connection.execute(
            "select taken, fallthrough, size from instructions where function='old'"
        ).fetchall() == [(None, None, None)]
        assert connection.execute(
            "select size from instructions where syntax = 'att' order by address"
        ).fetchall() == [(3,), (3,), (6,)]


def test_jump_collection_fills_zero_taken_contexts(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    profile, exe = _profiled_program(tmp_path, monkeypatch)
    profile.write_text(
        f"cmd: {exe}\npositions: instr\nevents: Ir\nob={exe}\n"
        "0x1004 2\njcnd=1/2 0x1000\n*\n0x1004 5\n"
        "desc: bench.collect-jumps=yes\n"
    )
    rows = bench.instruction_rows(profile, exe)
    assert rows[1][2] == 7
    assert rows[1][7:9] == (1, 6)
    profile.write_text(
        profile.read_text().replace("desc: bench.collect-jumps=yes\n", "")
    )
    assert bench.instruction_rows(profile, exe)[1][7:9] == (1, 1)


def test_jump_manifest_excludes_inherited_and_helper_images(tmp_path: Path) -> None:
    fixture = (Path(__file__).parent / "inputs/jumps.callgrind").read_text()
    for name in ("first", "second", "inherited"):
        (tmp_path / name).write_text(fixture)
    (tmp_path / "helper").write_text(
        fixture.replace("/fixture/program", "/fixture/helper")
    )
    manifest = tmp_path / "manifest"
    manifest.write_text(
        json.dumps(
            {
                "executable": "/fixture/program",
                "profiles": [
                    {"file": "first"},
                    {"file": "second"},
                    {"file": "inherited", "inherited_Ir": 13},
                    {"file": "helper"},
                ],
            }
        )
    )
    costs = bench.callgrind_instruction_data(manifest, Path("/fixture/program"))
    assert (costs[0x1142].count, costs[0x1142].taken, costs[0x1142].fallthrough) == (
        10,
        8,
        2,
    )


@pytest.mark.parametrize(
    "legacy,ambiguous", [(False, False), (True, False), (False, True)]
)
def test_recover_unknown_elf_sections(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, legacy: bool, ambiguous: bool
) -> None:
    exe = tmp_path / "program"
    exe.write_bytes(b"ELF fixture")
    disassembly = """0000000000001000 <_init>:
    1000: nop
0000000000001030 <puts@plt>:
    1030: jmp *0x2000(%rip)
0000000000001100 <main>:
    1100: call 1030 <puts@plt>
"""
    monkeypatch.setattr(
        bench, "run", lambda _cmd: subprocess.CompletedProcess([], 0, disassembly, "")
    )
    main = {0x1100: bench.InstructionCost(3 if legacy else 2, calls=2)}
    unknown = {0x401000: bench.InstructionCost(1), 0x401030: bench.InstructionCost(2)}
    targets = {0x1100: {0x401030}}
    if ambiguous:
        targets[0x1100].add(0x501030)
        unknown[0x501030] = bench.InstructionCost(1)
    bench.recover_callgrind_image_rows(exe, main, unknown, targets, True)
    if legacy or ambiguous:
        assert set(main) == {0x1100}
    else:
        assert main[0x1000].count == 1
        assert main[0x1030].count == 2
        assert main[0x1000].jumps_collected


def _sized(**functions: tuple[int, ...]) -> dict[str, object]:
    return {
        name: bench.asm_summary.CodeSize(*values) for name, values in functions.items()
    }


def test_code_size_report(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    configs = [bench.Config("llpc", "llpc"), bench.Config("llc", "llc")]
    results = [
        bench.Result(
            "a", "llpc", code_size=_sized(f=(10, 40, 100, 300), g=(5, 9, 0, 0))
        ),
        bench.Result("a", "llc", code_size=_sized(f=(8, 30, 90, 270), g=(5, 9, 0, 0))),
        bench.Result("b", "llpc", code_size=_sized(main=(4, 16, 4, 16))),
        bench.Result("b", "llc", "BUILD"),
    ]
    bench.report(results, configs, (), set(), top=1)
    output = capsys.readouterr().out
    assert output.split("code size", 1)[1] == (
        " without alignment padding (executed: dynamorio; ratio to llpc)\n"
        "\n"
        "static instructions  llpc         llc\n"
        "a                      15  13 (0.867)\n"
        "b                       4           -\n"
        "\n"
        "static bytes  llpc         llc\n"
        "a               49  39 (0.796)\n"
        "b               16           -\n"
        "\n"
        "executed instructions  llpc         llc\n"
        "a                       100  90 (0.900)\n"
        "b                         4           -\n"
        "\n"
        "executed bytes  llpc          llc\n"
        "a                300  270 (0.900)\n"
        "b                 16            -\n"
        "\n"
        "a: the functions with the most executed bytes in llpc\n"
        "function  executed llpc  executed llc  static llpc  static llc\n"
        "f                   300   270 (0.900)           40  30 (0.750)\n"
        "\n"
        "b: the functions with the most executed bytes in llpc\n"
        "function  executed llpc  executed llc  static llpc  static llc\n"
        "main                 16             -           16           -\n"
        "BUILD: b [llc] \n"
    )
    html = tmp_path / "report.html"
    bench.write_html_report(html, results, configs, (), set())
    text = html.read_text(encoding="utf-8")
    # The programs' totals are columns of the workload table; functions
    # have no table on the page.
    assert "Sizes are the code size without alignment padding." in text
    assert '"c1_executed_bytes": 270' in text
    assert '"function"' not in text


@pytest.mark.skipif(
    platform.system() != "Linux"
    or platform.machine() != "x86_64"
    or not all(shutil.which(tool) for tool in ("clang", "llc", "valgrind", "objdump")),
    reason="requires x86-64 Linux, clang, llc, valgrind and objdump",
)
def test_callgrind_live_code_bytes(tmp_path: Path) -> None:
    source = ROOT / "test/unit/inputs/bench_code_bytes.ll"
    assembly = tmp_path / "program.s"
    compiled = bench.run(
        ["llc", "-O3", "-relocation-model=pic", str(source), "-o", str(assembly)]
    )
    assert compiled.returncode == 0, compiled.stderr
    benchmark = bench.Benchmark("code_bytes", source)
    exe = bench.link(benchmark, [assembly])
    sizes = bench.object_code_sizes(benchmark, [assembly], exe)
    # Only the program's own functions, with @spin's padding left out.
    assert set(sizes) == {"spin", "main"}
    assert sizes["spin"] == bench.asm_summary.CodeSize(6, 11)
    bench.cached_callgrind(benchmark, exe, tmp_path / "state")
    rows = bench.cached_instruction_rows(
        exe.with_suffix(".callgrind"), exe, tmp_path / "state"
    )
    instructions = bench.asm_summary.read_instruction_rows(rows)
    bench.asm_summary.count_executed(sizes, instructions)
    assert sizes["spin"] == bench.asm_summary.CodeSize(6, 11, 15, 29)
    assert bench.asm_summary.summarize(instructions)["spin"].counts["padding"] > 0
    # With the padding, that after the return which aligns @main too.
    sizes = bench.object_code_sizes(benchmark, [assembly], exe, padding=True)
    bench.asm_summary.count_executed(sizes, instructions, padding=True)
    assert sizes["spin"] == bench.asm_summary.CodeSize(9, 32, 17, 41)


_IDENTITY_SCRIPT = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location("bench", sys.argv[1])
bench = importlib.util.module_from_spec(spec)
sys.modules["bench"] = bench
spec.loader.exec_module(bench)
print(bench.code_identity(bench._lto_ir, bench.lto_resolutions, bench._program_lto_ir))
print(bench.code_identity(bench._pgo_train_runs))
"""


def test_harness_identity_does_not_follow_the_hash_seed() -> None:
    """A frozenset constant, such as LTO_EXPORTED, keys the code that reads
    it by its items, not by the order string hashes give them."""
    assert bench._constant_text(frozenset(("b", "a"))) == "frozenset({'a', 'b'})"
    for value in (("x", 1), ("x",), (), "x", 1.5, None, (("a",), b"b")):
        assert bench._constant_text(value) == repr(value)
    assert bench._constant_text((frozenset("yx"),)) == "(frozenset({'x', 'y'}),)"
    for value in (frozenset(), frozenset(("one",))):
        assert bench._constant_text(value) == repr(value)
    keys = set()
    for seed in ("1", "2"):
        result = subprocess.run(
            [sys.executable, "-c", _IDENTITY_SCRIPT, str(ROOT / "scripts/bench.py")],
            capture_output=True,
            text=True,
            check=True,
            env={**os.environ, "PYTHONHASHSEED": seed},
        )
        keys.add(result.stdout)
    assert len(keys) == 1


def test_harness_identity_does_not_name_the_checkout(tmp_path: Path) -> None:
    """The same harness in another checkout keys its artifacts alike: the
    LTO identity reaches code_identity(), whose __file__ names the file."""
    shutil.copytree(
        ROOT / "scripts",
        tmp_path / "scripts",
        ignore=shutil.ignore_patterns("__pycache__"),
    )
    keys = set()
    for checkout in (ROOT, tmp_path):
        result = subprocess.run(
            [
                sys.executable,
                "-c",
                _IDENTITY_SCRIPT,
                str(checkout / "scripts/bench.py"),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        keys.add(result.stdout)
    assert len(keys) == 1


def _other_ticks(_cpus: list[int]) -> tuple[int, int]:
    return 0, 0


def test_harness_identity_follows_the_code_it_reaches(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """A key with the harness code that made an artifact misses once that
    code changes, without a format number, and not for unrelated edits."""
    bench.code_identity.cache_clear()
    first = bench.code_identity(bench.perf_stat)
    bench.code_identity.cache_clear()
    assert bench.code_identity(bench.perf_stat) == first
    monkeypatch.setattr(bench, "write_html_report", _other_ticks)
    bench.code_identity.cache_clear()
    assert bench.code_identity(bench.perf_stat) == first
    monkeypatch.setattr(bench, "cpu_ticks", _other_ticks)
    bench.code_identity.cache_clear()
    changed = bench.code_identity(bench.perf_stat)
    assert changed != first
    monkeypatch.undo()
    monkeypatch.setattr(bench, "MIN_TICKS", bench.MIN_TICKS + 1)
    bench.code_identity.cache_clear()
    assert bench.code_identity(bench.perf_stat) not in (first, changed)
    monkeypatch.undo()
    bench.code_identity.cache_clear()
    # Modules of scripts/ count whole: the instruction rows read asm_summary.
    parts: list[object] = []
    monkeypatch.setattr(bench, "digest", lambda value: parts.append(value) or "")
    bench.code_identity(bench.instruction_rows)
    names = [name for name, _part in parts[0]]  # ty: ignore[not-iterable]
    assert "module asm_summary.py" in names and "counted_rows" in names
    assert "report" not in names
    monkeypatch.undo()
    bench.code_identity.cache_clear()


def test_runtime_key_ignores_what_bench_leaves_next_to_the_program(
    tmp_path: Path,
) -> None:
    source = tmp_path / "source"
    source.mkdir()
    ll = source / "program.ll"
    ll.write_text("IR")
    (source / "data.txt").write_text("input")
    exe = source / "program"
    exe.write_bytes(b"binary")
    benchmark = bench.Benchmark("program", ll)
    state = tmp_path / "state"
    key = bench.runtime_key(benchmark, exe, state)
    (source / "program.dynamorio.d").mkdir()
    (source / "program.dynamorio.d" / "profile.dynamorio").write_text("{}")
    (source / "program.instructions.csv").write_text("rows")
    assert bench.runtime_key(benchmark, exe, state) == key
    (source / "data.txt").write_text("other input")
    assert bench.runtime_key(benchmark, exe, state) != key


def test_lto_resolutions_prevail_once_and_export_main(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The first definition of a name prevails and is final; a second one,
    such as another unit's common symbol, gets no flags; only main and the
    replaceable allocation functions stay visible outside LTO; undefined
    symbols resolve elsewhere."""
    tables = {
        "0.bc": (
            "version: 4\nproducer: 23.1.0\ntarget triple: x86_64-unknown-linux-gnu\n"
            "D------X main\nDU-----X printf\nD--C---- shared\nD------X malloc\n"
        ),
        "1.bc": "D--C---- shared\nD------X helper\nDU-----X malloc\n",
    }
    seen: list[tuple[list[str], object]] = []

    def run(command: list[str], **options: object) -> CompletedProcess[str]:
        seen.append((command, options.get("cwd")))
        return CompletedProcess(command, 0, tables[command[-1]], "")

    monkeypatch.setattr(bench, "run", run)
    assert bench.lto_resolutions(["0.bc", "1.bc"], tmp_path) == [
        "-r=0.bc,main,plx",
        "-r=0.bc,printf,",
        "-r=0.bc,shared,pl",
        "-r=0.bc,malloc,plx",
        "-r=1.bc,shared,",
        "-r=1.bc,helper,pl",
        "-r=1.bc,malloc,",
    ]
    assert all(cwd == tmp_path for _command, cwd in seen)


def test_lto_names_one_module_per_unit_or_program(tmp_path: Path) -> None:
    units = (bench.Unit(tmp_path / "a.c"), bench.Unit(tmp_path / "b.c"))
    program = bench.Benchmark(
        name="MultiSource/Benchmarks/X/p", source=tmp_path, multi_units=units
    )
    directory = bench.benchmark_directory(program)
    assert bench.ir_names(program, "thin") == [
        f"{directory}/0_a.ll",
        f"{directory}/1_b.ll",
    ]
    assert bench.ir_names(program, "full") == [f"{directory}.ll"]
    assert bench.lto_module_count(program, "thin") == 2
    assert bench.lto_module_count(program, "full") == 1


def _tool_directory(directory: Path, *names: str) -> Path:
    directory.mkdir(parents=True)
    for name in names:
        tool = directory / name
        tool.write_text("#!/bin/sh\n")
        tool.chmod(0o755)
    return directory


@pytest.fixture
def _build_tools(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(bench, "BUILD_ENV", None)


@pytest.mark.usefixtures("_build_tools")
def test_missing_build_tools_come_from_the_flake(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    shell = _tool_directory(tmp_path / "shell", "ninja")
    flake = _tool_directory(tmp_path / "store" / "bin", "cmake", "ninja", "tclsh")
    built: list[tuple[str, Path]] = []
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": str(shell), "X": "1"})
    monkeypatch.setattr(
        bench.toolchain,
        "flake_package",
        functools.partial(_flake_package, built, flake.parent),
    )
    assert bench.missing_tools(bench.SUITE_TOOLS) == ["cmake", "tclsh"]
    bench.configure_build_tools(bench.SUITE_TOOLS, tmp_path / "state")
    assert built == [("bench-build-tools", tmp_path / "state")]
    # Appended: the shell's own tools win; the compilers' environment stays.
    assert bench.build_tool("ninja") == str(shell / "ninja")
    assert bench.build_tool("cmake") == str(flake / "cmake")
    assert bench.build_env() == {"PATH": f"{shell}{os.pathsep}{flake}", "X": "1"}
    assert {"PATH": str(shell), "X": "1"} == bench.CLANG_ENV
    bench.configure_build_tools(bench.SUITE_TOOLS, tmp_path / "state")
    assert len(built) == 1


@pytest.mark.usefixtures("_build_tools")
def test_build_tools_already_on_path_change_nothing(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    shell = _tool_directory(tmp_path / "shell", "cmake", "ninja", "tclsh")
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": str(shell)})
    monkeypatch.setattr(bench.toolchain, "flake_package", _unexpected_flake)
    bench.configure_build_tools(bench.SUITE_TOOLS, tmp_path / "state")
    assert bench.BUILD_ENV is None


def _flake_package(
    built: list[tuple[str, Path]], store: Path, package: str, state: Path
) -> Path:
    built.append((package, state))
    return store


def _unexpected_flake(package: str, state: Path) -> Path:
    raise AssertionError(f"built {package} for {state}")


def _no_nix(package: str, state: Path) -> Path:
    raise bench.toolchain.ToolchainError(f"building {package} for {state}: no Nix")


@pytest.mark.usefixtures("_build_tools")
def test_setup_tools_missing_without_nix_fail_before_any_work(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    program = tmp_path / "MultiSource" / "sqlite3"
    program.mkdir(parents=True)
    (program / "CMakeLists.txt").write_text(
        "find_package(TCL)\nadd_custom_command(COMMAND ${TCL_TCLSH} x.tcl)\n"
    )
    other = tmp_path / "MultiSource" / "other"
    other.mkdir()
    (other / "CMakeLists.txt").write_text("llvm_multisource(other)\n")
    external = tmp_path / "external"
    external.mkdir()
    (external / "Makefile").write_text("all:\n")
    sqlite3 = bench.Benchmark("sqlite3", program, setup="ninja -C build t && :")
    plain = bench.Benchmark("other", other, setup="ninja -C build u")
    made = bench.Benchmark(
        "made", external, setup="cmake --build x --target t", external_build=external
    )
    assert bench.setup_tools(sqlite3) == {"ninja", "tclsh"}
    assert bench.setup_tools(plain) == {"ninja"}
    assert bench.setup_tools(made) == {"cmake", "make"}
    assert bench.setup_tools(bench.Benchmark("x", tmp_path / "x.ll")) == set()
    monkeypatch.setattr(bench.toolchain, "flake_package", _no_nix)
    tools = _tool_directory(tmp_path / "bin", "ninja")
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": str(tools)})
    bench.require_setup_tools([plain], tmp_path / "state")
    with pytest.raises(SystemExit, match=r"tclsh not found on PATH.*of sqlite3"):
        bench.require_setup_tools([sqlite3, plain], tmp_path / "state")
    _tool_directory(tmp_path / "tcl", "tclsh")
    path = os.pathsep.join((str(tools), str(tmp_path / "tcl")))
    monkeypatch.setattr(bench, "CLANG_ENV", {"PATH": path})
    bench.require_setup_tools([sqlite3, plain], tmp_path / "state")
    with pytest.raises(SystemExit, match=r"cmake, make|cmake not found"):
        bench.require_setup_tools([made], tmp_path / "state")


def _run_options(**changes: object) -> Namespace:
    values: dict[str, object] = {
        "no_run": False,
        "events": (),
        "callgrind": True,
        "profiler": "dynamorio",
        "pgo": "off",
    }
    return Namespace(**(values | changes))


def test_run_tools_follow_what_the_run_does(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    options = _run_options
    assert set(bench.run_tools(options())) == {"prlimit"}
    assert bench.run_tools(options(no_run=True, events=("cycles",))) == {}
    timed = bench.run_tools(options(events=("cycles",), callgrind=False))
    assert set(timed) == {"prlimit", "perf", "taskset"}
    assert "valgrind" in bench.run_tools(options(profiler="callgrind"))
    assert "setarch" in bench.run_tools(options(pgo="train"))
    monkeypatch.setattr(bench, "host_tool", HOST_TOOL)
    monkeypatch.setenv("PATH", str(_tool_directory(tmp_path / "bin", "prlimit")))
    bench.require_run_tools(options())
    with pytest.raises(SystemExit, match=r"perf, needed for timing .* on the shell's"):
        bench.require_run_tools(options(events=("cycles",)))


@pytest.mark.parametrize("flag", ["-j", "--jobs"])
def test_there_is_no_jobs_flag(flag: str, capsys: pytest.CaptureFixture[str]) -> None:
    with pytest.raises(SystemExit) as error:
        bench.build_parser().parse_args([flag, "4"])
    assert error.value.code == 2
    assert "unrecognized arguments" in capsys.readouterr().err


def test_job_limits_default_to_the_cpus(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(bench.os, "cpu_count", lambda: 6)
    monkeypatch.delenv("LLPC_SERVER", raising=False)
    args = bench.build_parser().parse_args([])
    bench.resolve_jobs(args)
    assert (args.build_jobs, args.profile_jobs, args.remote_jobs) == (6, 6, 6)
    args = bench.build_parser().parse_args(
        ["--build-jobs", "2", "--profile-jobs", "3", "--remote-jobs", "5"]
    )
    bench.resolve_jobs(args)
    assert (args.build_jobs, args.profile_jobs, args.remote_jobs) == (2, 3, 5)
    with pytest.raises(SystemExit):
        bench.build_parser().parse_args(["--profile-jobs", "0"])


def test_remote_jobs_follow_the_server(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(bench.os, "cpu_count", lambda: 6)
    monkeypatch.setenv("LLPC_SERVER", "http://127.0.0.1:1")
    asked: list[str] = []

    def info(_endpoint: str, path: str, **_options: object) -> dict[str, object]:
        asked.append(path)
        return {"jobs": 4}

    monkeypatch.setattr(bench, "request_json", info)
    assert bench.default_remote_jobs() == 6  # ceil(1.3 * 4)
    assert asked == ["/v1/info"]

    def unreachable(*_args: object, **_options: object) -> dict[str, object]:
        raise RuntimeError("compilation server: connection refused")

    monkeypatch.setattr(bench, "request_json", unreachable)
    assert bench.default_remote_jobs() == 6  # the CPUs


def test_remote_units_go_to_their_own_pool(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    remote = Namespace(kind="llpc", remote=True, label="remote")
    local = Namespace(kind="llpc", remote=False, label="local")
    llc = Namespace(kind="llc", remote=True, label="llc")
    seen: dict[str, str] = {}

    def compile_distinct(task: tuple[object, Path, object], build: Path) -> None:
        assert build == tmp_path
        seen[str(task[2])] = threading.current_thread().name.split("_")[0]

    monkeypatch.setattr(bench, "compile_distinct", compile_distinct)
    tasks = [(remote, tmp_path / "a.ll", "a"), (local, tmp_path / "b.ll", "b")]
    tasks.append((llc, tmp_path / "c.ll", "c"))
    monkeypatch.setenv("LLPC_SERVER", "http://127.0.0.1:1")
    bench.compile_units(tasks, tmp_path, 2, 3)
    assert seen == {"a": "remote", "b": "build", "c": "build"}
    monkeypatch.delenv("LLPC_SERVER")
    bench.compile_units(tasks, tmp_path, 2, 3)
    assert seen == {"a": "build", "b": "build", "c": "build"}


def _status_events(args: Namespace) -> list[dict[str, object]]:
    path = args.build / args.work_name / "status.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines()]


@pytest.mark.parametrize("quiet", [False, True])
def test_quiet_keeps_results_and_events(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    quiet: bool,
) -> None:
    source = tmp_path / "prog.ll"
    source.write_text("IR", encoding="utf-8")
    good = bench.Benchmark("prog", source, untimed="too short")
    bad = bench.Benchmark("bad", source, untimed="too short")
    monkeypatch.setattr(bench, "select", lambda *_args: [good, bad])
    monkeypatch.setattr(bench, "prepare_benchmark", lambda *_args: None)
    monkeypatch.setattr(
        bench,
        "prepare_ir",
        lambda *_args, **_options: {"prog": [source], "bad": "clang: no"},
    )
    monkeypatch.setattr(bench, "assembly", lambda *_args: tmp_path / "p.s")
    monkeypatch.setattr(
        bench, "measure", lambda *_args: (bench.Result("prog", "llc"), "exit 0\n", [])
    )
    monkeypatch.setattr(bench, "QUIET", quiet)
    args = Namespace(
        benchmarks=[str(source)],
        suite=tmp_path,
        set=None,
        code_size="all",
        config=["llc"],
        core="any",
        cpu=None,
        no_run=True,
        all_offsets=False,
        offsets=1,
        repeat=1,
        build=tmp_path / "state",
        march="",
        build_jobs=2,
        profile_jobs=2,
        remote_jobs=2,
        work_name="work",
        events=(),
        callgrind=False,
        html=None,
        json=tmp_path / "report.json",
        status_interval=0.0,
    )
    with pytest.raises(SystemExit):
        bench.run_benchmarks(args)
    captured = capsys.readouterr()
    # The results and their failure stay on stdout either way.
    assert "SETUP" in captured.out and "clang: no" in captured.out
    assert ("status" in captured.err) is not quiet
    assert ("suite name=ll" in captured.err) is not quiet
    assert ("benchmarks, llc" in captured.err) is not quiet
    events = _status_events(args)
    assert events[-1]["event"] == "summary"
    assert ("skipped", "program-build", "bad") in {
        (e["event"], e["phase"], e["name"]) for e in events
    }
    assert json.loads(args.json.read_text())["results"]


def test_quiet_and_status_interval_options() -> None:
    args = bench.build_parser().parse_args(["-q", "--status-interval", "5m"])
    assert args.quiet and args.status_interval == 300
    args = bench.build_parser().parse_args([])
    assert not args.quiet and args.status_interval == 300
    assert (
        bench.build_parser().parse_args(["--status-interval", "0"]).status_interval == 0
    )
    with pytest.raises(SystemExit):
        bench.build_parser().parse_args(["--status-interval", "soon"])
