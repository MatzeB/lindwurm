#!/usr/bin/env python3
"""Build, check and time benchmarks with our backend and with LLVM's.

    python scripts/bench.py                       # default set, llpc vs llc
    python scripts/bench.py fib2 sieve -c llpc -c clang --core e
    python scripts/bench.py -c main=llpc -c wip=llpc:~/dev/llparse_claude
    python scripts/bench.py test/queens.ll:13 --offsets 8 --json q.json

Benchmarks are llvm-test-suite programs, named by their path under
SingleSource/Benchmarks or any unique part of it, or local `.ll` files with
optional arguments after a colon. Without names, the set in
scripts/benchmarks.toml runs, less the entries it marks `skipped`; naming
one runs it all the same.

Each benchmark becomes one LLVM IR file, `clang -O3 -march=native` (see
--march) with Nix's hardening off, and every configuration (`-c`, repeatable,
`label=kind` to name it) compiles that same file to assembly, which is linked
with the system compiler. The JSON results record each file's SHA-256.

- `llpc`: cg_test.py of this checkout; `llpc:PATH` uses the checkout at PATH,
  to compare branches or commits.
- `llc`: `llc -O2`.
- `clang`: `clang -O3`, which optimizes the IR again before generating code.

The IR is built without hardening, since our backend refuses the attributes
it becomes (stack protectors, zeroing used registers on return, stack
probes); a warning says when the IR carries them anyway.

A test-suite program runs as the suite runs it: no arguments, stdin from its
`.reference_input` if there is one, and its output plus `exit N` must equal
its `.reference_output`. A local `.ll` has no reference; the first
configuration's output stands in. A failing check skips the timing.

Timing is `perf stat` of user-space events, pinned with `taskset` to one core
of the chosen type on a hybrid CPU. Small programs move by up to a quarter of
their time with the position of their code, so `--offsets N` builds N
variants with 0, 16, 32, ... bytes of unexecuted padding at the start of `.text`
and averages them, taking the median of the repetitions at each offset. Of the
programs in scripts/benchmarks.toml only those marked `layout_sensitive` take
N offsets, the others one, as their cycles do not move with the position;
`--all-offsets` gives every one N. Results are relative to the first
configuration.
"""

from __future__ import annotations

import argparse
import functools
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import time
import tomllib
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import NoReturn

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SET = ROOT / "scripts" / "benchmarks.toml"
DEFAULT_SUITE = Path(os.environ.get("LLVM_TEST_SUITE", "~/dev/llvm-test-suite"))
DEFAULT_BUILD = ROOT / "build" / "bench"
DEFAULT_EVENTS = ("cycles", "instructions", "branch-misses")
# The flags the test suite's CMake build records for these programs, and no
# hardening: distributions and compiler wrappers enable stack protectors and
# the like by default, which become attributes our backend refuses
# (x86/policy.py) and llc would pay for.
SUITE_FLAGS = (
    "-O3",
    "-DNDEBUG",
    "-w",
    "-fomit-frame-pointer",
    "-fno-stack-protector",
    "-fno-stack-clash-protection",
    "-fzero-call-used-regs=skip",
)
# Nix's compiler wrapper drops -march=native unless told not to, and adds its
# hardening flags ahead of ours.
CLANG_ENV = {**os.environ, "NIX_ENFORCE_NO_NATIVE": "0", "NIX_HARDENING_ENABLE": ""}
# Attributes llc acts on that our backend ignores: IR with them is not a fair
# comparison.
IGNORED_ATTRIBUTES = re.compile(
    r'\bssp(strong|req)?\b|"zero-call-used-regs"|"probe-stack"'
)
# Functions are 16-byte aligned, so finer padding moves nothing: 0, 16, 32 and
# 48 bytes are the positions a function can have within a cache line.
PAD_STEP = 16
# A run during which another thread of the pinned core was busy for more than
# this share of the time counts as disturbed: its cycles are too high.
DISTURBED = 0.05
# Runs shorter than this many scheduler ticks are not judged.
MIN_TICKS = 20


@dataclass(slots=True)
class Benchmark:
    name: str
    source: Path
    flags: tuple[str, ...] = ()
    args: tuple[str, ...] = ()
    stdin: Path | None = None
    reference: Path | None = None
    # Lines of generated numbers to feed on stdin instead of a file.
    numbers: int = 0
    # Build and check only: too short to time, or kept for its reference.
    timed: bool = True
    # Why the default set leaves it out; it still runs when named.
    skipped: str | None = None
    # Whether its cycles move with the position of its code, so that --offsets
    # applies; None where that was never measured, which counts as moving.
    layout_sensitive: bool | None = None

    @property
    def is_cxx(self) -> bool:
        return self.source.suffix in (".cpp", ".cc", ".cxx")

    @property
    def is_ll(self) -> bool:
        return self.source.suffix == ".ll"


@dataclass(slots=True)
class Config:
    label: str
    kind: str
    root: Path = ROOT


@dataclass(slots=True)
class Result:
    benchmark: str
    config: str
    status: str = "ok"
    detail: str = ""
    counters: dict[str, float] = field(default_factory=dict)
    spread: dict[str, tuple[float, float]] = field(default_factory=dict)
    static: dict[str, int] = field(default_factory=dict)
    compile_seconds: float = 0.0
    # Largest share of a run's time another thread of the pinned core was busy.
    disturbed: float = 0.0


def fail(message: str) -> NoReturn:
    raise SystemExit(f"bench.py: {message}")


# ------------------------------------------------------------ benchmark set


ENTRY_KEYS = {"path", "args", "stdin", "timed", "flags", "skipped", "layout_sensitive"}


def suite_benchmark(
    suite: Path, relative: str, entry: dict[str, object] | None = None
) -> Benchmark:
    """A test-suite program, with the options of its scripts/benchmarks.toml
    entry: `args`, `stdin = { numbers = N }`, `timed`, `flags`, `skipped`
    and `layout_sensitive`. A program without an entry was never measured
    for layout sensitivity."""
    layout_sensitive: bool | None = None
    if entry is not None:
        marked = entry.get("layout_sensitive", False)
        if not isinstance(marked, bool):
            fail(f"{relative}: layout_sensitive is true or false")
        layout_sensitive = marked
    entry = entry or {}
    unknown = set(entry) - ENTRY_KEYS
    if unknown:
        fail(f"{relative}: unknown keys {', '.join(sorted(unknown))}")
    source = suite / "SingleSource" / "Benchmarks" / relative
    if not source.exists():
        fail(f"no such benchmark: {source}")
    name = relative.rsplit(".", 1)[0]
    args = entry.get("args", [])
    flags = entry.get("flags", [])
    stdin = entry.get("stdin", {})
    timed = entry.get("timed", True)
    if not isinstance(args, list) or not isinstance(flags, list):
        fail(f"{relative}: args and flags are lists of strings")
    if not isinstance(stdin, dict) or set(stdin) - {"numbers"}:
        fail(f"{relative}: stdin is {{ numbers = N }}")
    if not isinstance(timed, bool):
        fail(f"{relative}: timed is true or false")
    skipped = entry.get("skipped")
    if skipped is not None and not isinstance(skipped, str):
        fail(f"{relative}: skipped is the reason, a string")
    numbers = stdin.get("numbers", 0)
    if not isinstance(numbers, int):
        fail(f"{relative}: stdin numbers is a count")
    if args:
        name += "@" + "_".join(str(arg) for arg in args)
    if numbers:
        name += f"@stdin{numbers}"
    benchmark = Benchmark(
        name=name,
        source=source,
        flags=tuple(str(flag) for flag in flags),
        args=tuple(str(arg) for arg in args),
        numbers=numbers,
        timed=timed,
        skipped=skipped,
        layout_sensitive=layout_sensitive,
    )
    base = source.with_suffix("")
    input_file = base.with_name(base.name + ".reference_input")
    reference = base.with_name(base.name + ".reference_output")
    if input_file.exists() and not numbers:
        benchmark.stdin = input_file
    # The reference output belongs to the suite's own way of running it.
    if reference.exists() and not args and not numbers:
        benchmark.reference = reference
    return benchmark


def default_set(suite: Path, listing: Path | None = None) -> list[Benchmark]:
    with (listing or DEFAULT_SET).open("rb") as file:
        entries = tomllib.load(file).get("benchmark", [])
    result = []
    for entry in entries:
        path = entry.get("path")
        if not isinstance(path, str):
            fail(f"a [[benchmark]] in {listing or DEFAULT_SET} has no path")
        result.append(suite_benchmark(suite, path, entry))
    return result


@functools.cache
def numbers_text(count: int) -> str:
    """`count` lines of small integers, some negative, the same every time."""
    return "".join(f"{i * 7 % 1000 - 300}\n" for i in range(count))


def select(
    specs: list[str], suite: Path, listing: Path | None = None
) -> list[Benchmark]:
    if not specs:
        return [b for b in default_set(suite, listing) if b.skipped is None]
    known: list[Benchmark] | None = None
    result = []
    for spec in specs:
        path, _, args = spec.partition(":")
        if path.endswith(".ll"):
            source = Path(path).expanduser().resolve()
            if not source.exists():
                fail(f"no such file: {path}")
            result.append(
                Benchmark(name=source.stem, source=source, args=tuple(args.split()))
            )
            continue
        suite_path = suite / "SingleSource" / "Benchmarks" / spec
        if suite_path.exists():
            result.append(suite_benchmark(suite, spec))
            continue
        if known is None:
            known = default_set(suite, listing)
        # A whole name or last component wins over a part of one: `sieve`
        # is Shootout/sieve, not also BenchmarkGame/nsieve-bits.
        matches = [b for b in known if spec in (b.name, b.name.rsplit("/", 1)[-1])]
        if not matches:
            matches = [b for b in known if spec in b.name]
        if not matches:
            fail(
                f"no benchmark matches '{spec}'; "
                "give a path under SingleSource/Benchmarks"
            )
        result.extend(match for match in matches if match not in result)
    return result


def parse_config(spec: str) -> Config:
    label, _, kind = spec.partition("=")
    if not kind:
        label, kind = spec.split(":", 1)[0], spec
    name, _, path = kind.partition(":")
    if name not in ("llpc", "llc", "clang"):
        fail(f"unknown configuration '{name}'; use llpc, llpc:PATH, llc or clang")
    if path and name != "llpc":
        fail("only llpc takes a checkout path")
    root = Path(path).expanduser().resolve() if path else ROOT
    if not (root / "cg_test.py").exists():
        fail(f"{root} has no cg_test.py")
    return Config(label=label, kind=name, root=root)


# ------------------------------------------------------------------ building


def run(
    command: list[str], cwd: Path | None = None
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command, capture_output=True, text=True, cwd=cwd, env=CLANG_ENV
    )


def compiler(benchmark: Benchmark) -> str:
    return "clang++" if benchmark.is_cxx else "clang"


def llvm_ir(benchmark: Benchmark, build: Path, march: str) -> Path:
    """The benchmark as LLVM IR, the one input every configuration compiles.
    Rebuilt when the source is newer or the command differs."""
    if benchmark.is_ll:
        return benchmark.source
    ll = build / "ir" / (benchmark.name.replace("/", "_") + ".ll")
    command = [
        compiler(benchmark),
        *SUITE_FLAGS,
        *([f"-march={march}"] if march else []),
        *benchmark.flags,
        "-S",
        "-emit-llvm",
        "-o",
        str(ll),
        str(benchmark.source),
    ]
    stamp = ll.with_suffix(".command")
    if (
        ll.exists()
        and ll.stat().st_mtime >= benchmark.source.stat().st_mtime
        and stamp.exists()
        and stamp.read_text(encoding="utf-8") == shlex.join(command)
    ):
        return ll
    ll.parent.mkdir(parents=True, exist_ok=True)
    result = run(command)
    if result.returncode:
        raise RuntimeError(f"clang: {result.stderr.strip()[-300:]}")
    stamp.write_text(shlex.join(command), encoding="utf-8")
    return ll


def assembly(benchmark: Benchmark, config: Config, ll: Path, build: Path) -> Path:
    """Compile the shared IR `ll` with `config`: every configuration reads
    the same file. `clang` optimizes it again before generating code."""
    out = build / config.label / (benchmark.name.replace("/", "_") + ".s")
    out.parent.mkdir(parents=True, exist_ok=True)
    if config.kind == "llpc":
        python = config.root / ".venv" / "bin" / "python"
        if not python.exists():
            python = Path(sys.executable)
        command = [str(python), "cg_test.py", "-o", str(out), str(ll)]
        result = run(command, cwd=config.root)
    elif config.kind == "llc":
        command = ["llc", "-O2", "-relocation-model=pic", "-o", str(out), str(ll)]
        result = run(command)
    else:
        result = run(["clang", "-O3", "-S", "-o", str(out), str(ll)])
    if result.returncode:
        lines = (result.stderr or result.stdout).strip().splitlines() or ["failed"]
        raise RuntimeError(lines[-1][:200])
    return out


def padded(asm: Path, offset: int) -> Path:
    """`asm` with `offset` bytes nothing executes at the start of `.text`."""
    if offset == 0:
        return asm
    text = asm.read_text(encoding="utf-8")
    match = re.search(r"^\s*\.text\s*$", text, re.MULTILINE)
    if match is None:
        text = f"\t.text\n\t.skip\t{offset}, 0xcc\n" + text
    else:
        end = match.end()
        text = text[:end] + f"\n\t.skip\t{offset}, 0xcc" + text[end:]
    out = asm.with_name(f"{asm.stem}.pad{offset}.s")
    out.write_text(text)
    return out


def link(benchmark: Benchmark, asm: Path) -> Path:
    exe = asm.with_suffix("")
    result = run([compiler(benchmark), "-o", str(exe), str(asm), "-lm"])
    if result.returncode:
        raise RuntimeError(f"link: {result.stderr.strip()[-200:]}")
    return exe


def static_counts(asm: Path) -> dict[str, int]:
    counts = {"insts": 0, "jmp": 0, "rsp": 0}
    for line in asm.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not line.startswith("\t") or not stripped or stripped[0] in ".#":
            continue
        counts["insts"] += 1
        opcode = stripped.split(None, 1)[0]
        counts["jmp"] += opcode == "jmp"
        counts["rsp"] += "(%rsp)" in stripped
    return counts


# ----------------------------------------------------------------- measuring


def _cpu_list(pmu: str) -> list[int]:
    """The CPUs of a hybrid PMU (`cpu_core`, `cpu_atom`), none if absent."""
    path = Path(f"/sys/devices/{pmu}/cpus")
    if not path.exists():
        return []
    result: list[int] = []
    for part in path.read_text(encoding="utf-8").strip().split(","):
        low, _, high = part.partition("-")
        result.extend(range(int(low), int(high or low) + 1))
    return result


def pick_cpu(core: str, cpu: int | None) -> tuple[int | None, str]:
    """The CPU to pin to, and the PMU prefix for its events: on a hybrid CPU
    each kind of core counts through its own PMU."""
    kinds = {"p": "cpu_core", "e": "cpu_atom"}
    if cpu is not None:
        pmu = next((pmu for pmu in kinds.values() if cpu in _cpu_list(pmu)), "")
        return cpu, pmu
    pmu = kinds.get(core, "")
    if pmu and not Path(f"/sys/devices/{pmu}").exists():
        pmu = ""
    if core == "any":
        return None, ""
    if not pmu:
        return None, ""
    first = (
        Path(f"/sys/devices/{pmu}/cpus")
        .read_text(encoding="utf-8")
        .strip()
        .split(",")[-1]
    )
    low, _, high = first.partition("-")
    # The last core of the kind: CPU 0 takes more interrupts.
    return int(high or low), pmu


def run_with_input(
    benchmark: Benchmark, command: list[str], capture: bool
) -> subprocess.CompletedProcess[str]:
    """Run `command` in the benchmark's directory, with its reference input,
    if any, on stdin; capture stdout only if asked, stderr always."""
    if benchmark.numbers:
        input_text = numbers_text(benchmark.numbers)
    elif benchmark.stdin:
        input_text = benchmark.stdin.read_text(encoding="utf-8")
    else:
        input_text = ""
    return subprocess.run(
        command,
        input=input_text,
        stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        # Some programs write binary output (ray's image); keep its bytes.
        errors="surrogateescape",
        timeout=600,
        cwd=benchmark.source.parent,
    )


def execute(benchmark: Benchmark, exe: Path) -> str:
    """What the test suite compares: stdout, then `exit N` on a line."""
    result = run_with_input(benchmark, [str(exe), *benchmark.args], capture=True)
    output = result.stdout
    if output and not output.endswith("\n"):
        output += "\n"
    return output + f"exit {result.returncode}\n"


def siblings(cpu: int) -> list[int]:
    """The other hardware threads of `cpu`'s core."""
    path = Path(f"/sys/devices/system/cpu/cpu{cpu}/topology/thread_siblings_list")
    if not path.exists():
        return []
    result: list[int] = []
    for part in path.read_text(encoding="utf-8").strip().split(","):
        low, _, high = part.partition("-")
        result.extend(range(int(low), int(high or low) + 1))
    return [other for other in result if other != cpu]


def cpu_ticks(cpus: list[int]) -> tuple[int, int]:
    """Busy and total ticks of `cpus` so far, from /proc/stat."""
    busy = total = 0
    wanted = {f"cpu{cpu}" for cpu in cpus}
    for line in Path("/proc/stat").read_text(encoding="utf-8").splitlines():
        fields = line.split()
        if fields and fields[0] in wanted:
            ticks = [int(value) for value in fields[1:9]]
            idle = ticks[3] + ticks[4]  # idle, iowait
            busy += sum(ticks) - idle
            total += sum(ticks)
    return busy, total


def perf_stat(
    benchmark: Benchmark,
    exe: Path,
    events: tuple[str, ...],
    pmu: str,
    cpu: int | None,
    repeat: int,
) -> tuple[list[dict[str, float]], float]:
    """Counters of `repeat` runs, and the largest share of time that another
    hardware thread of the pinned core was busy during one of them, which
    slows the benchmark down. Each run is its own `perf stat`, so each gets
    the whole input; `perf stat -r` would share one stdin."""
    names = [f"{pmu}/{event}/u" if pmu else f"{event}:u" for event in events]
    command = ["perf", "stat", "-x", ",", "-e", ",".join(names)]
    if cpu is not None:
        command += ["taskset", "-c", str(cpu)]
    command += [str(exe), *benchmark.args]
    others = siblings(cpu) if cpu is not None else []
    runs: list[dict[str, float]] = []
    disturbed = 0.0
    for _ in range(repeat):
        before = cpu_ticks(others)
        result = run_with_input(benchmark, command, capture=False)
        after = cpu_ticks(others)
        # /proc/stat counts 10 ms ticks: a run shorter than a few of them
        # says nothing either way.
        if after[1] - before[1] >= MIN_TICKS * max(len(others), 1):
            share = (after[0] - before[0]) / (after[1] - before[1])
            disturbed = max(disturbed, share)
        counters = parse_perf(result.stderr, events, names)
        if not counters:
            return [], disturbed
        runs.append(counters)
    return runs, disturbed


def parse_perf(
    output: str, events: tuple[str, ...], names: list[str]
) -> dict[str, float]:
    counters: dict[str, float] = {}
    for line in output.splitlines():
        fields = line.split(",")
        if len(fields) < 3:
            continue
        for event, name in zip(events, names, strict=True):
            if fields[2] == name and fields[0].replace(".", "").isdigit():
                counters[event] = float(fields[0])
    return counters


# ------------------------------------------------------------------- driving


def measure(
    benchmark: Benchmark,
    config: Config,
    asm: Path,
    expected: str | None,
    args: argparse.Namespace,
    pmu: str,
    cpu: int | None,
) -> tuple[Result, str | None]:
    result = Result(benchmark.name, config.label, static=static_counts(asm))
    exe = link(benchmark, asm)
    output = execute(benchmark, exe)
    if expected is not None and output != expected:
        result.status = "WRONG"
        result.detail = "output differs from " + (
            "reference" if benchmark.reference else "the first configuration"
        )
        return result, output
    if args.no_run or not benchmark.timed:
        return result, output
    samples: dict[str, list[float]] = {}
    offsets = (
        args.offsets
        if args.all_offsets or benchmark.layout_sensitive is not False
        else 1
    )
    for index in range(offsets):
        variant = link(benchmark, padded(asm, index * PAD_STEP))
        runs, disturbed = perf_stat(
            benchmark, variant, args.events, pmu, cpu, args.repeat
        )
        result.disturbed = max(result.disturbed, disturbed)
        if not runs:
            result.status = "NOPERF"
            result.detail = "perf stat reported nothing; is perf_event_paranoid <= 2?"
            return result, output
        # The median of the repetitions: now and then a run takes several
        # times the branch misses of the others, with the same code.
        for event in runs[0]:
            values = sorted(counters[event] for counters in runs if event in counters)
            samples.setdefault(event, []).append(values[len(values) // 2])
    # The mean over code positions, which all count.
    for event, values in samples.items():
        result.counters[event] = sum(values) / len(values)
        result.spread[event] = (min(values), max(values))
    return result, output


def fmt(value: float) -> str:
    for unit, scale in (("G", 1e9), ("M", 1e6), ("K", 1e3)):
        if abs(value) >= scale:
            return f"{value / scale:.3g}{unit}"
    return f"{value:.3g}"


def report(
    results: list[Result],
    configs: list[Config],
    events: tuple[str, ...],
    untimed: set[str],
) -> None:
    """Tables of the timed benchmarks per event, then static counts of all."""
    by = {(r.benchmark, r.config): r for r in results}
    benchmarks = list(dict.fromkeys(r.benchmark for r in results))
    timed = [b for b in benchmarks if b not in untimed]
    base = configs[0].label
    width = max(len(b) for b in benchmarks) + 2
    for event in events if timed else ():
        print(f"\n{event} (mean; ratio to {base})")
        print(" " * width + "".join(f"{c.label:>20}" for c in configs))
        totals = dict.fromkeys((c.label for c in configs), 0.0)
        complete = True
        for name in timed:
            cells = []
            base_value = by[name, base].counters.get(event)
            for config in configs:
                r = by[name, config.label]
                value = r.counters.get(event)
                if value is None:
                    cells.append(f"{r.status:>20}")
                    complete = False
                    continue
                totals[config.label] += value
                text = fmt(value)
                if config.label != base and base_value:
                    text += f" ({value / base_value:.2f})"
                low, high = r.spread.get(event, (value, value))
                if high > low:
                    text += f" ±{(high - low) / 2 / value:.0%}"
                if r.disturbed > DISTURBED:
                    text += "!"
                cells.append(f"{text:>20}")
            print(f"{name:<{width}}" + "".join(cells))
        if complete and len(timed) > 1:
            cells = []
            for config in configs:
                text = fmt(totals[config.label])
                if config.label != base and totals[base]:
                    text += f" ({totals[config.label] / totals[base]:.2f})"
                cells.append(f"{text:>20}")
            print(f"{'total':<{width}}" + "".join(cells))
    print("\nstatic: instructions / jmp / (%rsp) accesses")
    print(" " * width + "".join(f"{c.label:>20}" for c in configs))
    for name in benchmarks:
        cells = []
        for config in configs:
            s = by[name, config.label].static
            text = f"{s['insts']}/{s['jmp']}/{s['rsp']}" if s else "-"
            cells.append(f"{text:>20}")
        print(f"{name:<{width}}" + "".join(cells))
    disturbed = [r for r in results if r.disturbed > DISTURBED]
    if disturbed:
        print(
            f"\n! {len(disturbed)} result(s) ran while another thread of the "
            "pinned core was busy (up to "
            f"{max(r.disturbed for r in disturbed):.0%} of a run): their cycles "
            "are too high. Rerun on a quiet machine, or pick a core with --cpu."
        )
    for r in results:
        if r.status != "ok":
            print(f"{r.status}: {r.benchmark} [{r.config}] {r.detail}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("benchmarks", nargs="*", help="names, paths or FILE.ll[:ARGS]")
    parser.add_argument(
        "-c",
        "--config",
        action="append",
        help="llpc, llpc:PATH, llc or clang, optionally LABEL=...; repeatable "
        "(default: llpc and llc)",
    )
    parser.add_argument("--core", choices=("p", "e", "any"), default="p")
    parser.add_argument("--cpu", type=int, help="pin to this CPU instead")
    parser.add_argument("-r", "--repeat", type=int, default=3)
    parser.add_argument(
        "--offsets",
        type=int,
        default=1,
        help="code offsets to average, for layout-sensitive benchmarks",
    )
    parser.add_argument(
        "--all-offsets",
        action="store_true",
        help="--offsets for every benchmark, not only layout-sensitive ones",
    )
    parser.add_argument(
        "-e",
        "--events",
        default=",".join(DEFAULT_EVENTS),
        help="comma-separated perf events (default: %(default)s)",
    )
    parser.add_argument("--suite", type=Path, default=DEFAULT_SUITE)
    parser.add_argument(
        "--march",
        default="native",
        help="-march for building the IR, '' for none (default: %(default)s)",
    )
    parser.add_argument(
        "--set", type=Path, help="benchmark list (default: scripts/benchmarks.toml)"
    )
    parser.add_argument("--build", type=Path, default=DEFAULT_BUILD)
    parser.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--no-run", action="store_true", help="build and check only")
    parser.add_argument("--json", type=Path, help="write the results here")
    args = parser.parse_args()
    args.events = tuple(e for e in args.events.split(",") if e)
    args.suite = args.suite.expanduser()
    if args.offsets < 1:
        fail("--offsets must be at least 1")

    benchmarks = select(args.benchmarks, args.suite, args.set)
    configs = [parse_config(spec) for spec in (args.config or ["llpc", "llc"])]
    if len({c.label for c in configs}) != len(configs):
        fail("configuration labels must differ; name them with LABEL=...")
    cpu, pmu = pick_cpu(args.core, args.cpu)
    load = float(Path("/proc/loadavg").read_text(encoding="utf-8").split()[0])
    if load > 1.5 and not args.no_run:
        print(
            f"warning: load average {load:.1f}; other work skews the timing",
            file=sys.stderr,
        )
    where = "" if args.all_offsets or args.offsets == 1 else " if layout-sensitive"
    print(
        f"{len(benchmarks)} benchmarks, {', '.join(c.label for c in configs)}; "
        f"cpu {cpu if cpu is not None else 'any'}, {args.offsets} offset(s)"
        f"{where}, "
        f"{args.repeat} run(s) each",
        file=sys.stderr,
    )

    # One IR file per benchmark, which every configuration compiles.
    irs: dict[str, Path | str] = {}
    ir_hashes: dict[str, str] = {}
    for benchmark in benchmarks:
        try:
            ll = llvm_ir(benchmark, args.build, args.march)
        except RuntimeError as error:
            irs[benchmark.name] = str(error)
            continue
        irs[benchmark.name] = ll
        text = ll.read_text(encoding="utf-8")
        ir_hashes[benchmark.name] = hashlib.sha256(text.encode()).hexdigest()
        # Only the IR itself, not what comments say about it.
        code = "\n".join(
            line for line in text.splitlines() if not line.lstrip().startswith(";")
        )
        if IGNORED_ATTRIBUTES.search(code):
            print(
                f"warning: {benchmark.name}: the IR has attributes llc honors and "
                "our backend ignores (stack protector, zero-call-used-regs, "
                "probe-stack); the comparison is not fair",
                file=sys.stderr,
            )

    # Build everything in parallel; running happens one at a time below.
    def build(pair: tuple[Benchmark, Config]) -> tuple[Path | None, str, float]:
        benchmark, config = pair
        ll = irs[benchmark.name]
        if isinstance(ll, str):
            return None, ll, 0.0
        start = time.monotonic()
        try:
            asm = assembly(benchmark, config, ll, args.build)
            return asm, "", time.monotonic() - start
        except RuntimeError as error:
            return None, str(error), time.monotonic() - start

    pairs = [(b, c) for b in benchmarks for c in configs]
    with ThreadPoolExecutor(args.jobs) as pool:
        built = iter(list(pool.map(build, pairs)))

    results: list[Result] = []
    for benchmark in benchmarks:
        expected = (
            benchmark.reference.read_text(encoding="utf-8", errors="surrogateescape")
            if benchmark.reference
            else None
        )
        for config in configs:
            asm, error, seconds = next(built)
            if asm is None:
                results.append(Result(benchmark.name, config.label, "BUILD", error))
                continue
            print(f"  {benchmark.name} [{config.label}]", file=sys.stderr)
            result, output = measure(benchmark, config, asm, expected, args, pmu, cpu)
            result.compile_seconds = seconds
            if expected is None and output is not None and result.status == "ok":
                expected = output
            results.append(result)

    untimed = {b.name for b in benchmarks if not b.timed}
    report(results, configs, args.events if not args.no_run else (), untimed)
    if args.json:
        args.json.write_text(
            json.dumps(
                {
                    "command": shlex.join(sys.argv),
                    "cpu": cpu,
                    "march": args.march,
                    "ir_sha256": ir_hashes,
                    "configs": [
                        {"label": c.label, "kind": c.kind, "root": str(c.root)}
                        for c in configs
                    ],
                    "results": [asdict(r) for r in results],
                },
                indent=1,
            )
        )
    if any(r.status in ("WRONG", "BUILD") for r in results):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
