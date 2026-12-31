#!/usr/bin/env python3
"""Build, check and time benchmarks with our backend and with LLVM's.

    python scripts/bench.py                       # default set, llpc vs llc
    python scripts/bench.py fib2 sieve -c llpc -c llc --core e
    python scripts/bench.py -c main=llpc -c wip=llpc:~/dev/llparse_claude
    python scripts/bench.py test/inputs/queens.ll:13 --offsets 8 --json q.json
    python scripts/bench.py --external example=/path/to/build --no-run -c llc
    python scripts/bench.py --external-flake example=/path/to/suite --no-run

Benchmarks are llvm-test-suite programs, named by their path under
SingleSource/Benchmarks (as the --html page shows it, or without that
directory) or any unique part of it, a MultiSource program by
its directory (`MultiSource/Benchmarks/Olden/bh`), or local `.ll` files with
optional arguments after a colon. Without names, the set in
scripts/benchmarks.toml runs, less the entries it marks `skipped`, and of
those only the SingleSource ones, `code_size = "small"`, unless --code-size
asks for the MultiSource ones ("medium") or all. LLVM workloads must also
belong to upstream TEST_SUITE_BENCHMARKING_ONLY. --include-unsuitable opts
into upstream exclusions and skipped entries, even when naming one explicitly.
The upstream inventory needs CMake on first use, including for SingleSource.
Explicit source paths use matching TOML entries, including their
compiler flags and run settings; a path absent from the list uses suite defaults.
SingleSource entries with `suite_settings = true` also use CMake's compile
flags, run command and lit check, including floating-point tolerances and
hashed output. `target` names the CMake executable when its name differs
from the source stem.

Repeatable --external [NAME=]BUILD_DIR discovers workloads from .test files
in an already configured CMake build, with compile_commands.json and optional
bench.toml metadata. RUN specifies the executable, arguments, working directory
and stdin; explicit diff/fpcmp checks and zstd decompression verify raw output.
All external runs require exit zero; VERIFY-EXIT-STATUS explicitly selects
self-checking programs, otherwise absent VERIFY warns. Missing references
fail. BENCH: lines supply optional TOML metadata such as untimed = "why";
bench.toml entries override it. Without positional names, --external selects
its unskipped workloads instead of the LLVM default set. Sources, headers and
runtime data are hashed by contents, including ignored files; no Git checkout
is required. See doc/bench.md, "External suites", for the complete build and
test grammar.
--external-flake [SUITE=]DIR[#PACKAGE] first builds a locked local flake's
package (default: benchmark) with nix build, then consumes its prepared output.
Store paths, including their hashes, identify the build in artifact keys;
all runtime writes go to private copies, never the store.

Each translation unit becomes one LLVM IR file, `clang -O3 -march=native`
(see --march) with Nix's hardening off, and every configuration (`-c`,
repeatable, `label=kind` to name it) compiles that same file to assembly,
which is linked with the system compiler. The JSON results record the
SHA-256 of a benchmark's IR. A MultiSource program's units, their flags, its
arguments, input and output check come from the test suite configured with
CMake under the state directory, done on first use. Building it needs
cmake and ninja, and sqlite3's input tclsh; those the shell lacks come from
the root flake (doc/bench.md, "Toolchain"). A failed setup, or clang
failing on one of its sources, reports SETUP for that program and lets the
other benchmarks continue. Clang compiles the programs' sources in parallel
(`--build-jobs`).

- `llpc`: cg_test.py of this checkout; `llpc:PATH` uses the checkout at PATH,
  to compare branches or commits. `@ARG` suffixes pass options to cg_test.py,
  such as `exp=llpc@--regalloc-experiment=loop-read-weight`, to compare a
  default-off heuristic from the same checkout.
- `llc`: `llc -O3` (`-O2` before 2026-10-28).
- `gcc`: GCC 15.3.0, the root flake's bench-gcc, built once per --state,
  compiles the C and C++ sources of the translation units instead of their
  IR, with the same flags; `@ARG` suffixes add gcc options. gcc assembles
  its output, which is linked as the others are (doc/bench.md, "GCC").

LLPC_SERVER=http://127.0.0.1:8765 routes llpc compilation through cg_server.py.
The service must match the configuration's compiler content hash. cg_mux.py
can prepare pristine revisions on demand; LLPC_REMOTE_FALLBACK=local permits
local compilation on admission rejection. See doc/compilation_server.md.

--toolchain selects clang, clang++, llc and objdump: `llvm23` (default) or
`llvm21`, the root flake's bench-llvm23 (LLVM 23.1.0) or bench-llvm21
(21.1.8), built with Nix once per --state and kept under STATE/toolchains;
`path`, the ones on PATH in the shell's environment; `path:DIR`, those in
DIR. A pinned toolchain goes first on PATH, without the shell's Nix compiler
wrapper flags. The JSON results and the cache keys record its store path and
the compilers' versions (doc/bench.md, "Toolchain").

Every process bench.py starts, compilers, build steps and benchmarks alike,
finds its tools on a PATH of store paths alone: the toolchain's, then the
root flake's bench-path (shell, coreutils, CMake, Ninja, Tcl, Make,
util-linux, diff, zstd, valgrind), built once per --state. The compilers
see nothing else of the shell's environment but TMPDIR and the PYTHON* and
LLVM_* variables their keys hash. perf, which has to suit the running
kernel, and git and nix come from the shell's PATH. --host-path keeps the
shell's PATH and environment for everything, as --toolchain path does
(doc/bench.md, "PATH").

There is no clang configuration: `clang -O3` on the optimized IR would
optimize it a second time, which is not a baseline.

Artifacts live in --state (default ~/llparse_bench_state; --build is an
alias), which every run should share: entries are keyed by everything that
decides them, so a stale hit would be a bug of a key. Each entry is one
file, data/<hash>.<kind>, written under a .tmp-* name and renamed into
place once complete; no lock guards them, a missing file is a miss, and
processes making the same entry at once make the same content. A run reads
the entries it uses through hard links in its private work/run-*/
directory, which also holds its executables, profiles unpacked from their
archives and a writable runtime-data snapshot. --work-name NAME selects
another group instead of work, still with unique run-* children. The
printed artifact path also appears in JSON as work_directory.
IR is one entry per translation unit: suite IR keys include the unit's
source and flags, the compiler, flags, -march and the suite commit; an LLVM
suite checkout must have no staged, modified or untracked files. Assembly
keys include compiler identity and IR contents. llpc assembly keys hash
tracked compiler code/data and the actual x86/gen and llvm_ir/gen content,
including transitive analysis/LLVM-printer dependencies and the Python
interpreter.
Docs/tests/scripts and checkout paths are excluded: identical code in separate
checkouts or docs-only commits reuses assembly; generated-table content changes
invalidate entries. Each run compiles from a snapshot of that code in the
state, so edits during the run do not reach it. An llpc checkout with
uncommitted changes is refused unless --allow-dirty, which snapshots the
changes, untracked compiler files included (doc/bench.md, "Cache keys").
Keys hash the environment variables a tool reads (Nix's wrapper flags and
PATH for clang, the interpreter settings for llpc), not the shell's session
or the checkout it was opened in, and the harness code that makes the
artifact (code_identity()). Linking drops the `-rpath $out/lib` a Nix shell
adds, so the same assembly links to the same bytes from any checkout.
Perf and profiler keys include the executable's identity (entry point,
loaded sections with their addresses, symbols; not file layout, .comment or
build-id), arguments, stdin, the runtime directory's name and files, the
fixed environment benchmarks run in, tool version, CPU and kernel. Perf also
includes the host, the frequency governor, turbo, SMT, events and
repetition count, and reuses samples only if taken pinned, undisturbed by
the core's other thread and on a quiet machine; otherwise it measures again
and keeps both. --remeasure-perf collects new samples and preserves older
measurements. Linking and output checks still run on every invocation. Only
fresh perf measurements sharing a state serialize on perf.lock, even on
different cores (shared caches/power budgets). Cache hits, compilation,
checks, --no-run and -e ''/profiling do not take it. The CMake build of the
test suite, the one directory entry, is configured under its own lock;
programs run in private snapshots. Other compilation/profiling may still
disturb timing. Explicit instruction-database writers use a separate
database lock.

A run ends with a cache summary (hits and entries made, by kind) and evicts
entries unused for --max-age (30 days) and, the least recently used first,
those over --max-size (200 GiB, less on a fuller disk), never one used
within a day; --no-gc skips that. --gc evicts and exits, --gc-dry-run lists
what would go, --state-usage prints the state's size by kind
(doc/bench.md, "Eviction").

--pgo train builds each program instrumented with clang alone, as the
--lto mode builds it, runs it on its SMALL_PROBLEM_SIZE input where the
suite has one that leaves the code alone, else on its measured input
(flagged), and compiles the IR with the merged profile; --pgo path:FILE uses
a given .profdata. The profile is an entry keyed by the program, its flags,
the LTO mode and the training input, the IR by the profile's contents.
Never on by default; -c gcc is refused (doc/bench_pgo.md).

The IR is built without hardening: our backend refuses some of the
attributes it becomes (stack probes), and the others (stack protectors,
zeroing used registers on return) cost both compilers alike; a warning says
when the IR carries them anyway.

A test-suite program runs as the suite runs it: no arguments, stdin from its
`.reference_input` if there is one, and its output plus `exit N` must equal
its `.reference_output`. A MultiSource program runs in a copy of its
directory with the arguments and input of its lit test, and the suite's
`fpcmp` checks its output (stdout and stderr, as the suite's timeit collects
them) with the test's tolerance. A local `.ll` has no reference; the first
configuration's output stands in. A failing check skips the timing.

Timing is `perf stat` of user-space events, pinned with `taskset` to one core
of the chosen type on a hybrid CPU. After building, a short activity snapshot
chooses a core within the launch affinity, considering its SMT siblings too.
The controller stays off that physical core during perf; startup output and
JSON record the CPU type, siblings and controller affinity. --cpu overrides
selection; --core any disables pinning. This is not a substitute for a quiet
machine: the disturbed note still flags sibling activity during samples.
Small programs move by up to a quarter of
their time with the position of their code, so `--offsets N` builds N
variants with 0, 16, 32, ... bytes of unexecuted padding at the start of
`.text`, or of `.text.hot.` where a profile put functions there, and averages
them, taking the median of the repetitions at each offset. Of the
programs in scripts/benchmarks.toml only those marked `layout_sensitive` take
N offsets, the others one, as their cycles do not move with the position;
`--all-offsets` gives every one N. Results are relative to the first
configuration.

`--profile` runs each checked program under DynamoRIO after timing and reports
executed instructions as `Ir`. Empty perf events (`-e ''`) imply --profile;
--no-run suppresses both measurements. `untimed = "why"` suppresses perf
only, and a run that asked for timing says why each such program has none.
`spread = "what and why"` notes a timed program whose cycles vary between
runs of one binary, which such a run prints as well.
These runs need no quiet machine and go in parallel (`--profile-jobs`).
Select one argument variant by its full name, such as `bigfib@th_75000`; a
source path selects all its variants.

Nix builds the root flake's pinned DynamoRIO (tools/dynamorio) once per
--state; setup failures report SETUP. Unsupported process behavior or a
failed profile reports DYNAMORIO with a --profiler callgrind hint, without
caching partial counts.
The validated process protocol is fork followed by execve. Successful
execveat/fexecve, concurrent exec and vfork/posix_spawn are rejected.
PROGRAM.dynamorio is a manifest of disjoint process/image segments;
PROGRAM.dynamorio.asm annotates executable instructions, including unexecuted
ones. PROGRAM.profile points to the selected profile. Ir includes shared
objects; instruction rows cover only the benchmark executable. REP counts
once per machine instruction. See doc/bench.md for the process policy.

--profile-summary prints instruction classes. --callgrind and
--callgrind-summary remain aliases for --profile and --profile-summary;
these spellings do not select the profiler. --profiler callgrind explicitly
selects Valgrind, with --dump-instr=yes and --collect-jumps=yes. It writes
PROGRAM.callgrind (raw for single-process runs, otherwise a segment manifest)
and PROGRAM.callgrind.asm. Use raw profiles with callgrind_annotate.
profile_processes = true skips Callgrind's process detection probe; its LLVM
IR preload helper is never loaded by perf or DynamoRIO. Callgrind counts REP
as VEX loop iterations; whole-process totals also differ in loader paths.
Benchmark subprocesses disable core dumps. Shared instruction rows, summaries,
HTML, dynamic comparisons and DuckDB work with either profiler.

`--profiler bolt` uses BOLT's binary instrumentation (`llvm-bolt` from LLVM_BOLT
or PATH; `nix build .#bolt`). Its Ir counts only the executable's own functions
that BOLT can rewrite; it refuses fork/exec programs (doc/bench.md).

`--instruction-db PATH` (implies `--profile`) appends the run to a DuckDB
database for statistics over the whole set; it needs the `bench` dependency
group (`uv run --group bench scripts/bench.py ...`), nothing else does. Each
run adds a row to `runs`, one per program and configuration to `programs`
(benchmark, configuration label and kind, compiler commit or version,
executable and IR hashes) and every instruction of the executable's code
to `instructions`: function, address in the executable, execution count
(0 if it never ran), prefixes such as `rep`, `lock` or `notrack`
(space-separated; REX bytes and encoding pseudo-prefixes are dropped), the
AT&T-syntax mnemonic, operands, and `normalized`, the mnemonic with a
condition code folded into its family (`jcc`, `setcc`, `cmovcc`), taken and
fallthrough counts (NULL without jump data), syntax, and `size`, the encoded
length in bytes. Older rows keep their Intel syntax marker. The view
`latest_programs` holds the newest run of each benchmark and configuration:

    select p.config, sum(i.count) from instructions i
    join latest_programs p using (program)
    where i.mnemonic = 'vzeroupper' group by p.config

`--code-bytes` reports the code size without alignment padding, side by
side with the ratio to the first configuration: per program and function the
instructions and bytes of its objects, and with a profile the instructions
that ran and their bytes, as often as they ran (doc/bench.md, "Code size").
It implies --profile unless --no-run. `--include-padding` counts the padding
too.

`--html PATH` writes the same results as an HTML page of two tables: per
suite a chart of the geometric means of the other configurations' cycles
and Ir relative to the first one's, a bar per build mode, then every
workload with those ratios as mini-bars, flags for what stands out, and each
configuration's counters, static counts, code sizes and compile time. Both
list the benchmarks of all suites together, the suite (`llvm` for
llvm-test-suite, an external suite's name, `local` for .ll files) in a
column before the name, which is the program's path in its suite
(`SingleSource/Benchmarks/Misc/pi`). The tables are Pivoette's
`<pivoette-table>` element, each with a `<pivoette-editor>` that opens on
demand to sort, filter, pivot or chart it; the page loads them from
PIVOETTE_ELEMENT, so viewing it needs network access, unless
--inline-pivoette puts the library into the page. `--from-json
RESULTS.json` (repeatable) writes that page from saved --json results,
merged, without running anything (doc/bench.md, "HTML reports and saved
results").
"""

from __future__ import annotations

import argparse
import contextlib
import csv
import dataclasses
import fcntl
import functools
import hashlib
import html
import importlib
import inspect
import json
import math
import os
import re
import shlex
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import tomllib
import types
import urllib.request
import uuid
from collections import Counter
from collections.abc import Callable, Collection, Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
from dataclasses import asdict, dataclass, field, fields
from itertools import pairwise, starmap
from pathlib import Path
from typing import Any, NoReturn

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from cg_client import (
    AdmissionRejectedError,
    compile_remote,
    request_json,
    server_info,
    set_busy_hook,
)
from scripts import (
    asm_summary,
    bench_cache,
    bench_status,
    bolt_profile,
    dynamorio,
    toolchain,
)
from scripts.compiler_identity import (
    COMPILER_DIRECTORIES as COMPILER_DIRECTORIES,
)
from scripts.compiler_identity import (
    checkout_dirty as checkout_dirty,
)
from scripts.compiler_identity import (
    compiler_files as compiler_files,
)
from scripts.compiler_identity import (
    compiler_source_file as compiler_source_file,
)
from scripts.compiler_identity import (
    compiler_source_hash as compiler_source_hash,
)

normalize_mnemonic = asm_summary.normalize_mnemonic
split_instruction = asm_summary.split_instruction

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SET = ROOT / "scripts" / "benchmarks.toml"
PIVOETTE_ELEMENT = "https://matzeb.github.io/pivoette/pivoette-element.js"
DEFAULT_SUITE = Path(os.environ.get("LLVM_TEST_SUITE", "~/dev/llvm-test-suite"))
DEFAULT_BUILD = Path("~/llparse_bench_state")
# The test suite configured with CMake, for the sources, flags, commands and
# checks of its programs; configured on first use.
SUITE_BUILD = ROOT / "build" / "test-suite"
DEFAULT_EVENTS = ("cycles", "instructions", "branch-misses")
# The flags the test suite's CMake build records for these programs, and no
# hardening: distributions and compiler wrappers enable stack protectors and
# the like by default, which become attributes both compilers would pay for
# and some of which our backend refuses (x86/policy.py).
SUITE_FLAGS = (
    "-O3",
    "-DNDEBUG",
    "-w",
    "-fomit-frame-pointer",
    "-fno-stack-protector",
    "-fno-stack-clash-protection",
    "-fzero-call-used-regs=skip",
)


def without_self_rpath(environment: dict[str, str]) -> dict[str, str]:
    """`environment` without the `-rpath $out/lib` that the stdenv setup of a
    Nix shell puts in front of the linker flags. `out` is a directory below
    the checkout the shell was opened in; it does not exist, so no library
    comes from it, but it would name that checkout in the RUNPATH of every
    executable, in the loaded `.dynstr`. Without it, the same assembly
    links to the same bytes from any checkout or state directory
    (doc/bench.md, "Cache keys")."""
    out = environment.get("out")
    if not out:
        return dict(environment)
    self_rpath = f"{out}/lib"
    result = dict(environment)
    for name, value in environment.items():
        if not name.startswith("NIX_LDFLAGS"):
            continue
        words = value.split()
        kept: list[str] = []
        index = 0
        while index < len(words):
            if words[index] == "-rpath" and words[index + 1 : index + 2] == [
                self_rpath
            ]:
                index += 2
                continue
            kept.append(words[index])
            index += 1
        result[name] = " ".join(kept)
    return result


# Nix's compiler wrapper drops -march=native unless told not to, and adds its
# hardening flags ahead of ours.
CLANG_ENV = without_self_rpath(
    {**os.environ, "NIX_ENFORCE_NO_NATIVE": "0", "NIX_HARDENING_ENABLE": ""}
)
# What the compilers read from the environment: Nix's wrappers their flags,
# tools come from PATH, llpc runs under the interpreter settings. A cache key
# hashes these, not the shell's session, terminal and per-shell temporary
# directory, nor the checkout it was opened in.
TOOL_VARIABLES = ("PATH", "PYTHONHASHSEED", "PYTHONPATH", "PYTHONNOUSERSITE")
TOOL_PREFIXES = (
    "NIX_CFLAGS",
    "NIX_LDFLAGS",
    "NIX_CC",
    "NIX_BINTOOLS",
    "NIX_HARDENING_ENABLE",
    "NIX_ENFORCE",
    "NIX_DONT_SET_RPATH",
)
# Benchmarks run in a small environment built here, as lit runs the suite's
# tests: the run depends on nothing else, its environment's size included,
# which places the stack, and its key hashes it. Only PATH comes from the
# shell, for finding the tools that run the program (prlimit, taskset,
# perf, drrun); the programs name no tool. Like lit, no locale variable
# passes, so programs run in the C locale: the locale a shell names may be
# missing from the C library the programs link (Nix's glibc on another
# distribution), and consumer-typeset then stops with an error. HOME is no
# directory, so that no program reads the user's files (sqlite3's
# ~/.sqliterc), and the time zone is the same on every machine. A workload
# that needs another value sets it in its `environment` table.
BENCHMARK_VARIABLES = ("PATH",)
BENCHMARK_FIXED = {"HOME": "/dev/null", "TZ": "UTC"}


def tool_environment(environment: dict[str, str]) -> dict[str, str]:
    """The variables of `environment` that configure the compilers."""
    return {
        name: value
        for name, value in environment.items()
        if name in TOOL_VARIABLES or name.startswith(TOOL_PREFIXES)
    }


def benchmark_environment(environment: dict[str, str]) -> dict[str, str]:
    """The environment a benchmark runs in, with PATH from `environment`."""
    return {
        **{
            name: value
            for name, value in environment.items()
            if name in BENCHMARK_VARIABLES
        },
        **BENCHMARK_FIXED,
    }


BENCHMARK_ENV = benchmark_environment(dict(os.environ))
# The tools that stay the host's and run in the shell's environment: perf,
# whose events and counters have to suit the running kernel, and git and
# nix, which read the checkouts and build the flakes and leave no trace in a
# result.
HOST_TOOLS = frozenset(("perf", "git", "nix"))
# What a compiler still sees of the shell with the flake's PATH: the
# variables the assembly keys hash (PYTHON* for llpc, LLVM_* for llc) and
# where temporary files go.
KEPT_PREFIXES = ("PYTHON", "LLVM_")
KEPT_VARIABLES = ("TMPDIR",)
# The tools bench.py and the suites' steps run by name, which the flake's
# bench-path has to have: the shell of setup steps, the build tools, the
# wrappers in front of a program, the checks of its output and callgrind.
PATH_TOOLS = (
    "sh",
    "cmake",
    "ninja",
    "tclsh",
    "make",
    "prlimit",
    "taskset",
    "setarch",
    "diff",
    "zstd",
    "valgrind",
)
# Where the processes bench.py starts find their tools (configure_path()):
# the store path of the flake's bench-path, None for the shell's PATH
# (--host-path); and llvm-bolt's directory, from the flake's bolt.
TOOL_PATH: dict[str, str | None] = {"store": None, "bolt": None}


def base_environment() -> dict[str, str]:
    """What the environment of the compilers and build tools starts from:
    the shell's with --host-path, else built from scratch with the flake's
    bench-path as PATH and the store it is in as NIX_STORE, keeping only
    KEPT_PREFIXES and KEPT_VARIABLES."""
    store = TOOL_PATH["store"]
    if store is None:
        return dict(os.environ)
    kept = {
        name: value
        for name, value in os.environ.items()
        if name in KEPT_VARIABLES or name.startswith(KEPT_PREFIXES)
    }
    # Nix's linker wrapper gives the programs a RUNPATH entry for each
    # library directory below NIX_STORE, and without it for every one: the
    # clang driver's /lib/x86_64-linux-gnu, say, on Debian.
    return {
        **kept,
        "PATH": str(Path(store) / "bin"),
        "NIX_STORE": str(Path(store).parent),
    }


def configure_path(host: bool, state: Path, bolt: bool = False) -> None:
    """Make every process bench.py starts, but those of HOST_TOOLS, find its
    tools on a PATH of store paths alone, the bin directory of the root
    flake's bench-path, built once per `state` (doc/bench.md, "PATH"); and
    llvm-bolt, for `bolt`, in the flake's bolt unless LLVM_BOLT names one.
    With `host`, everything keeps the shell's PATH."""
    global BENCHMARK_ENV, CLANG_ENV
    if host:
        TOOL_PATH.update(store=None, bolt=None)
        return
    try:
        store = toolchain.flake_package(toolchain.PATH_PACKAGE, state=state)
        if bolt and not os.environ.get("LLVM_BOLT"):
            bolt_store = toolchain.flake_package(toolchain.BOLT_PACKAGE, state=state)
            TOOL_PATH["bolt"] = str(bolt_store / "bin")
    except toolchain.ToolchainError as error:
        fail(f"{error}\n--host-path runs every tool from the shell's PATH instead")
    if missing := [tool for tool in PATH_TOOLS if not (store / "bin" / tool).is_file()]:
        fail(
            f"the root flake's {toolchain.PATH_PACKAGE} ({store}) lacks "
            f"{', '.join(missing)}; --host-path takes them from the shell's PATH"
        )
    TOOL_PATH["store"] = str(store)
    BENCHMARK_ENV = {**BENCHMARK_ENV, "PATH": str(store / "bin")}
    CLANG_ENV = {
        **base_environment(),
        "NIX_ENFORCE_NO_NATIVE": "0",
        "NIX_HARDENING_ENABLE": "",
    }
    tool_version.cache_clear()
    info(f"PATH: {store}/bin, the flake's {toolchain.PATH_PACKAGE}")


def host_output(command: list[str], cwd: Path | None = None) -> str:
    """checked_run() for a tool of HOST_TOOLS, in the shell's environment."""
    result = run([host_command(command[0]), *command[1:]], cwd, env=dict(os.environ))
    if result.returncode:
        fail(f"{shlex.join(command)}: {result.stderr.strip()[-300:]}")
    return result.stdout.strip()


def host_command(tool: str) -> str:
    """`tool` of HOST_TOOLS by its path, which the shell's PATH gives: the
    programs it starts run with the flake's PATH, which does not have it."""
    return shutil.which(tool) or tool


# The --toolchain of this run, with the store path of a pinned one.
TOOLCHAIN: dict[str, str | None] = {"spec": "path", "store": None}


def toolchain_environment(
    environment: dict[str, str], directory: Path
) -> dict[str, str]:
    """`environment` with `directory` first on PATH and without the flags a
    Nix shell gives its own compiler wrappers: the wrapper in `directory`
    adds its own, and the shell must not change what a pinned clang does."""
    result = {
        name: value
        for name, value in environment.items()
        if not name.startswith(TOOL_PREFIXES)
    }
    result["PATH"] = os.pathsep.join(
        filter(None, (str(directory), environment.get("PATH")))
    )
    return result


def configure_toolchain(spec: str, state: Path) -> None:
    """Make clang, clang++, llc and objdump come from the --toolchain `spec`
    (scripts/toolchain.py) in every compiler process and cache key."""
    global CLANG_ENV
    store = None
    try:
        selected = toolchain.parse_toolchain(spec)
        directory = selected.directory
        if selected.package:
            store = toolchain.flake_package(selected.package, state=state)
            directory = store / "bin"
    except toolchain.ToolchainError as error:
        fail(f"--toolchain {spec}: {error}")
    if directory is not None:
        if not (directory / "clang").is_file() or not (directory / "llc").is_file():
            fail(f"--toolchain {spec}: {directory} has no clang and llc")
        CLANG_ENV = without_self_rpath(
            {
                **toolchain_environment(base_environment(), directory),
                "NIX_ENFORCE_NO_NATIVE": "0",
                "NIX_HARDENING_ENABLE": "",
            }
        )
    tool_version.cache_clear()
    TOOLCHAIN["spec"] = spec
    TOOLCHAIN["store"] = str(store) if store else None
    clang = tool_version("clang")["version"].splitlines()[0]
    info(f"toolchain {spec}: {clang}")


# The compiler of the gcc configuration, the root flake's bench-gcc, whatever
# the --toolchain; set by configure_gcc() when a run has one.
GCC: dict[str, str | None] = {"store": None}
GCC_ENV: dict[str, str] = {}
# Flags of the suites' compile commands that only clang knows.
CLANG_ONLY_FLAGS = frozenset({"-fno-define-target-os-macros"})
# The C standard of clang 23 and 21; gcc_command() gives it to gcc.
GCC_C_STANDARD = "-std=gnu17"


def configure_gcc(state: Path) -> None:
    """Build bench-gcc once per `state` and compile and assemble the gcc
    configuration with it, in the environment of a pinned toolchain."""
    global GCC_ENV
    try:
        store = toolchain.flake_package(toolchain.GCC_PACKAGE, state=state)
    except toolchain.ToolchainError as error:
        fail(f"-c gcc: {error}")
    directory = store / "bin"
    if not (directory / "gcc").is_file() or not (directory / "g++").is_file():
        fail(f"-c gcc: {directory} has no gcc and g++")
    GCC_ENV = without_self_rpath(
        {
            **toolchain_environment(base_environment(), directory),
            "NIX_ENFORCE_NO_NATIVE": "0",
            "NIX_HARDENING_ENABLE": "",
        }
    )
    GCC["store"] = str(store)
    gcc_version.cache_clear()
    info(f"gcc: {gcc_version('gcc')['version'].splitlines()[0]}")


@functools.cache
def gcc_version(tool: str) -> dict[str, str]:
    """The path and version of `tool`, gcc or g++, of bench-gcc."""
    path = Path(str(GCC["store"])) / "bin" / tool
    return {
        "path": str(path.resolve()),
        "version": checked_run([str(path), "--version"]),
    }


# Attributes llc acts on that our backend ignores: IR with them is not a fair
# comparison.
IGNORED_ATTRIBUTES = re.compile(r'"probe-stack"')
# Functions are 16-byte aligned, so finer padding moves nothing: 0, 16, 32 and
# 48 bytes are the positions a function can have within a cache line.
PAD_STEP = 16
# A run during which another thread of the pinned core was busy for more than
# this share of the time counts as disturbed: its cycles are too high.
DISTURBED = 0.05
# Seconds our backend may take for one translation unit, and a program for
# one run.
COMPILE_TIMEOUT = 1800
RUN_TIMEOUT = 120
# A run's limit grows with the machine's load, up to this factor, and with
# the time the program's first configuration took, by this one: several
# suites at once slow a program down well beyond its own time, and a long
# program needs more than the fixed limit (doc/bench.md, "Timeouts").
TIMEOUT_LOAD_CAP = 8.0
TIMEOUT_REFERENCE_FACTOR = 10.0
# Callgrind runs a program some 50 times slower.
CALLGRIND_TIMEOUT = 3600
# Runs shorter than this many scheduler ticks are not judged.
MIN_TICKS = 20


@dataclass(slots=True, frozen=True)
class Unit:
    """One translation unit, with the flags it is compiled with besides
    SUITE_FLAGS and -march."""

    source: Path
    flags: tuple[str, ...] = ()

    @property
    def is_cxx(self) -> bool:
        return self.source.suffix in (".cpp", ".cc", ".cxx", ".C")


@dataclass(slots=True)
class Benchmark:
    name: str
    # The source file, or for a MultiSource program its directory.
    source: Path
    flags: tuple[str, ...] = ()
    args: tuple[str, ...] = ()
    environment: tuple[tuple[str, str], ...] = ()
    stdin: Path | None = None
    reference: Path | None = None
    # Lines of generated numbers to feed on stdin instead of a file.
    numbers: int = 0
    # Why perf does not time it: too short, mostly library code, never
    # measured. Checks and profiling still run.
    untimed: str | None = None
    # What is known about how its cycles vary between runs of one binary,
    # and why; a timing run prints it.
    spread: str | None = None
    # Skip the uninstrumented probe for programs known to fork or exec.
    profile_processes: bool = False
    # Why the default set leaves it out; LLVM opt-ins need --include-unsuitable.
    skipped: str | None = None
    # An inventory-only exclusion outside the configured LLVM suite layout.
    # Explicit opt-ins report this reason before setup or compilation.
    unavailable: str | None = None
    # Whether its cycles move with the position of its code, so that --offsets
    # applies; None where that was never measured, which counts as moving.
    layout_sensitive: bool | None = None
    # "small" for a SingleSource program, "medium" for a MultiSource one.
    code_size: str = "small"
    # The translation units of a MultiSource program; a SingleSource program
    # is `source` with `flags`.
    multi_units: tuple[Unit, ...] = ()
    # Where the program runs; its source directory unless it has data files.
    workdir: Path | None = None
    # A shell command that puts the program's data files and reference output
    # into `workdir`, the suite build's own step after linking it.
    setup: str | None = None
    libraries: tuple[str, ...] = ("-lm",)
    # The options of the test suite's `fpcmp` that checks the output; None to
    # compare it exactly. `hash_output` compares its MD5 instead, as the
    # suite's HashProgramOutput.sh does.
    fpcmp: tuple[str, ...] | None = None
    hash_output: bool = False
    fpcmp_tool: Path | None = None
    # External tests use raw output, explicit checks and content-keyed sources.
    external_build: Path | None = None
    verify_commands: tuple[tuple[str, ...], ...] = ()
    verify_inputs: tuple[Path, ...] = ()
    # VERIFY-EXIT-STATUS, or a legacy NO_REFERENCE_OUTPUT program such as
    # 7zip, which prints its own speed: only its exit status counts.
    exit_status_only: bool = False
    # Serialize only shared CMake configuration/runtime-data generation.
    setup_lock: Path | None = None
    # Snapshot before any executable runs; outputs must not alter cache keys.
    runtime_files: tuple[tuple[str, str], ...] | None = None
    runtime_origin: str | None = None
    # Seconds the first native run took, which later limits scale with.
    reference_seconds: float | None = None
    # The lit test of a configured program, which --pgo looks up in the
    # SMALL_PROBLEM_SIZE configuration for a training input.
    lit_test: Path | None = None
    # --pgo's training input: auto, small or same (doc/bench_pgo.md).
    pgo_train: str = "auto"
    # An external workload's training workloads, .test files beside it that
    # run the same executable, which `auto` trains on (BENCH: pgo_train).
    pgo_train_tests: tuple[Path, ...] = ()

    @property
    def units(self) -> tuple[Unit, ...]:
        return self.multi_units or (Unit(self.source, self.flags),)

    @property
    def is_cxx(self) -> bool:
        return any(unit.is_cxx for unit in self.units)

    @property
    def run_directory(self) -> Path:
        return self.workdir or self.source.parent

    @property
    def is_ll(self) -> bool:
        return self.source.suffix == ".ll"

    @property
    def timed(self) -> bool:
        """Whether perf times it: no reason says otherwise."""
        return self.untimed is None


# How the llc configuration compiles; part of its assembly cache key.
LLC_OPTIONS = ("-O3", "-relocation-model=pic")


@dataclass(slots=True)
class Config:
    label: str
    kind: str
    root: Path = ROOT
    # For llpc, the snapshot of the compiler the run compiles with
    # (`snapshot_compiler()`), and whether it has changes not committed.
    source: Path | None = None
    source_sha256: str = ""
    dirty: bool = False
    # cg_test.py options for llpc, from `@ARG` suffixes.
    args: tuple[str, ...] = ()
    source_revision: str = ""
    remote: bool = True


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
    profiler: str = "dynamorio"
    profiles: list[dict[str, Any]] = field(default_factory=list)
    instruction_summary: list[dict[str, str | int | bool]] = field(default_factory=list)
    # --code-bytes: the program's functions, by name, without padding unless
    # code_padding (--include-padding).
    code_size: dict[str, asm_summary.CodeSize] = field(default_factory=dict)
    code_padding: bool = False
    # The build mode (build_mode()) of the run: results of one benchmark and
    # configuration in different modes stay apart on a merged page.
    mode: str = "plain"


def fail(message: str) -> NoReturn:
    raise SystemExit(f"bench.py: {message}")


# ------------------------------------------------------- persistent artifacts


def digest(value: object) -> str:
    """Hash a versioned, canonical description of an artifact's inputs."""
    data = json.dumps({"schema": 1, "inputs": value}, sort_keys=True).encode()
    return hashlib.sha256(data).hexdigest()


SCRIPTS = Path(__file__).resolve().parent
_SIMPLE = (str, int, float, bool, bytes, type(None))


def _simple_value(value: object) -> bool:
    """A constant whose repr names it whole and independent of checkouts."""
    if isinstance(value, (tuple, frozenset)):
        return all(_simple_value(item) for item in value)
    return isinstance(value, _SIMPLE)


def _constant_text(value: object) -> str:
    """The repr of a `_simple_value()` constant, with the items of a
    frozenset sorted: its own repr follows the string hashes, which differ
    from one process to the next unless PYTHONHASHSEED fixes them. Any
    other constant, a tuple included, is its repr."""
    if isinstance(value, frozenset):
        items = sorted(_constant_text(item) for item in value)
        return f"frozenset({{{', '.join(items)}}})" if items else "frozenset()"
    if isinstance(value, tuple):
        items = [_constant_text(item) for item in value]
        return f"({items[0]},)" if len(items) == 1 else f"({', '.join(items)})"
    return repr(value)


def _code_names(code: types.CodeType) -> Iterator[str]:
    yield from code.co_names
    for constant in code.co_consts:
        if isinstance(constant, types.CodeType):
            yield from _code_names(constant)


@functools.cache
def code_identity(*roots: Callable[..., object]) -> str:
    """A hash of the harness code that makes an artifact: the source of
    `roots` and of the functions, classes and constants of this file they
    refer to, transitively, and the whole file of any other module of
    scripts/ they reach (asm_summary, dynamorio, bolt_profile). A cache key
    with it misses once that code changes, without a format number someone
    has to remember to raise, and still hits after unrelated edits of this
    file (doc/bench.md, "Cache keys"). Names are followed by the globals of
    the function using them, attribute names included, which errs towards
    hashing more."""
    parts: dict[str, str] = {}
    pending: list[object] = list(roots)
    seen: set[int] = set()  # id-ok: the objects are module globals, alive.
    while pending:
        item = inspect.unwrap(pending.pop())  # ty: ignore[invalid-argument-type]
        if id(item) in seen:  # id-ok: see above
            continue
        seen.add(id(item))  # id-ok: see above
        if isinstance(item, types.ModuleType):
            path = Path(getattr(item, "__file__", "") or "")
            if path.resolve().parent == SCRIPTS:
                parts[f"module {path.name}"] = file_hash(path)
            continue
        if not isinstance(item, (types.FunctionType, type)):
            continue
        module = sys.modules.get(item.__module__)
        path = Path(getattr(module, "__file__", "") or "/").resolve()
        if path != Path(__file__).resolve():
            if path.parent == SCRIPTS:
                parts[f"module {path.name}"] = file_hash(path)
            elif path.is_relative_to(ROOT) and not path.is_relative_to(ROOT / ".venv"):
                # Code of this repository elsewhere, such as a test's stand-in;
                # the standard library and packages are the interpreter's.
                with contextlib.suppress(OSError, TypeError):
                    name = f"{item.__module__}.{item.__qualname__}"
                    parts[name] = inspect.getsource(item)
            continue
        parts[item.__qualname__] = inspect.getsource(item)
        functions = (
            [item]
            if isinstance(item, types.FunctionType)
            else [
                member
                for member in vars(item).values()
                if isinstance(member, types.FunctionType)
            ]
        )
        for function in functions:
            namespace = function.__globals__
            for name in _code_names(function.__code__):
                # Module metadata such as __file__ names the checkout, which
                # keys leave out (doc/bench.md, "Cache keys").
                if name not in namespace or name.startswith("__"):
                    continue
                value = namespace[name]
                if callable(value) or isinstance(value, types.ModuleType):
                    pending.append(value)
                elif _simple_value(value):
                    parts[f"constant {name}"] = _constant_text(value)
    return digest(sorted(parts.items()))


def write_atomically(path: Path, text: str) -> None:
    """Write `text` to `path` through a temporary file renamed into place,
    so that a reader, a report page say, never finds it half written."""
    temporary = bench_cache.temporary_name(path)
    try:
        temporary.write_text(text, encoding="utf-8")
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def file_hash(path: Path) -> str:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


# Section header flag and types of the ELF format.
SHF_ALLOC = 0x2
SHT_NOBITS = 8
SHT_SYMTAB = 2
SHT_STRTAB = 3
SHT_DYNSYM = 11
# Section indices from SHN_LORESERVE on are special (absolute, common).
SHN_LORESERVE = 0xFF00


def executable_identity(path: Path, *, symbols: bool = True) -> str:
    """What decides how an x86-64 ELF executable runs and how its profiles
    name its code, as a hash: the entry point, every section the loader maps
    (code, data, `.interp`, `.dynamic` with its NEEDED libraries and RUNPATH)
    with its address, and the symbol table and its names, from which
    callgrind and objdump name functions. Not the file layout, `.comment`,
    debug sections or a build-id note, which change nothing that runs
    (doc/bench.md, "Cache keys"). Other files hash whole. Without `symbols`,
    only the nonempty mapped sections count, and the dynamic symbols name
    their section rather than number it: `--emit-relocs` keeps empty
    sections, which renumber those after them."""
    data = path.read_bytes()
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        return "file:" + hashlib.sha256(data).hexdigest()
    entry, section_offset = struct.unpack_from("<Q8xQ", data, 24)
    entry_size, count, names_index = struct.unpack_from("<HHH", data, 58)
    sections = [
        struct.unpack_from("<IIQQQQIIQQ", data, section_offset + i * entry_size)
        for i in range(count)
    ]
    names = sections[names_index]
    digest = hashlib.sha256(b"elf-identity-1")
    digest.update(struct.pack("<Q", entry))

    def name_of(section: tuple[int, ...]) -> bytes:
        start = names[4] + section[0]
        return data[start : data.index(b"\0", start)]

    section_names = [name_of(section) for section in sections]
    for section, name in zip(sections, section_names, strict=True):
        kind, flags, address, offset, size = section[1:6]
        table = symbols and (
            kind == SHT_SYMTAB or (kind == SHT_STRTAB and name == b".strtab")
        )
        if not (flags & SHF_ALLOC or table) or name == b".note.gnu.build-id":
            continue
        if not symbols and size == 0:
            continue  # --emit-relocs keeps empty sections such as .tm_clone_table.
        digest.update(struct.pack("<IIQQQ", len(name), kind, flags, address, size))
        digest.update(name)
        if kind == SHT_DYNSYM and not symbols:
            symbols_data = data[offset : offset + size]
            digest.update(_symbols_by_section_name(symbols_data, section_names))
        elif kind != SHT_NOBITS:
            digest.update(data[offset : offset + size])
    return "elf:" + digest.hexdigest()


def _symbols_by_section_name(table: bytes, sections: list[bytes]) -> bytes:
    """An ELF64 symbol table with each symbol's section index (`st_shndx`)
    replaced by the name of that section, of the `sections` by index."""
    result = bytearray()
    for start in range(0, len(table), 24):
        index = struct.unpack_from("<H", table, start + 6)[0]
        result += table[start : start + 6]
        if 0 < index < SHN_LORESERVE:
            result += b"\1" + sections[index] + b"\0"
        else:
            result += b"\0" + table[start + 6 : start + 8]
        result += table[start + 8 : start + 24]
    return bytes(result)


def checked_run(command: list[str], cwd: Path | None = None) -> str:
    result = run(command, cwd=cwd)
    if result.returncode:
        fail(f"{shlex.join(command)}: {result.stderr.strip()[-300:]}")
    return result.stdout.strip()


def git_version(root: Path) -> str:
    """A commit identifies a build only when its entire checkout is clean."""
    status = host_output(
        ["git", "status", "--porcelain", "--untracked-files=all"], root
    )
    if status:
        fail(f"{root}: checkout has staged, modified or untracked files:\n{status}")
    return host_output(["git", "rev-parse", "HEAD"], root)


@functools.cache
def tool_version(tool: str) -> dict[str, str]:
    return {
        "path": str(
            Path(shutil.which(tool, path=CLANG_ENV.get("PATH")) or tool).resolve()
        ),
        "version": checked_run([tool, "--version"]),
    }


@functools.cache
def host_tool_version(tool: str) -> dict[str, str]:
    """tool_version() of `tool` of HOST_TOOLS, from the shell's PATH."""
    return {
        "path": str(Path(host_command(tool)).resolve()),
        "version": host_output([tool, "--version"]),
    }


def march_flags(march: str) -> list[str]:
    """The compiler options of --march: `-march=` its first word, then the
    options that follow it, as `haswell -mtune=znver4` gives
    `-march=haswell -mtune=znver4`; just the options when the first word
    is one, as build_march() makes of `--march ''` with --cflags."""
    if not march.split() or march.startswith("-"):
        return march.split()
    cpu, *options = march.split()
    return [f"-march={cpu}", *options]


def build_march(march: str, cflags: str) -> str:
    """--march with --cflags appended: march_flags() gives both to every
    compiler command, and every cache key that holds the march holds them."""
    return " ".join([*march.split(), *cflags.split()])


def native_cpu(march: str) -> str:
    # -march=native changes IR across hosts with the same compiler version.
    if march.split()[:1] != ["native"]:
        return ""
    return cpu_identity()


@functools.cache
def cpu_identity() -> str:
    fields = (
        "vendor_id",
        "cpu family",
        "model",
        "model name",
        "stepping",
        "microcode",
        "flags",
    )
    return "\n".join(
        line
        for line in Path("/proc/cpuinfo")
        .read_text(encoding="utf-8")
        .split("\n\n", 1)[0]
        .splitlines()
        if line.split(":", 1)[0].strip() in fields
    )


def symlink(target: Path, alias: Path) -> None:
    """Replace a convenience link atomically, including between processes."""
    alias.parent.mkdir(parents=True, exist_ok=True)
    temporary = alias.with_name(f".{alias.name}.{os.getpid()}.{time.time_ns()}")
    temporary.symlink_to(os.path.relpath(target, alias.parent))
    temporary.replace(alias)


@contextmanager
def file_lock(path: Path) -> Iterator[None]:
    """Serialize fresh timing (perf.lock), the CMake setup of the test
    suite, the one cache entry that is a directory, and writers of an
    instruction database. The kernel releases it when its holder dies, so
    it leaves no stale state; nothing else in the state takes a lock."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


# The descriptors of the locks this process holds on its work directories.
WORK_LOCKS: list[int] = []


def create_work_directory(state: Path, name: str) -> str:
    """Retain an invocation's private files below a named group in the
    state, in a directory locked while this process lives, which no GC
    removes meanwhile (`bench_cache.hold()`)."""
    group = state / name
    group.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="run-", dir=group))
    WORK_LOCKS.append(bench_cache.hold(directory))
    return str(directory.relative_to(state))


# Cache hits and misses of this process by kind, for the summary a run ends
# with; threads of one run add to them.
CACHE_USES: Counter[tuple[str, bool]] = Counter()
CACHE_USES_LOCK = threading.Lock()


def count_use(stage: str, hit: bool) -> None:
    with CACHE_USES_LOCK:
        CACHE_USES[stage, hit] += 1
    TRACKER.note_cache(stage, hit)


# The progress of the running run_benchmarks(): its jobs by phase, the
# status blocks and the event file (scripts/bench_status.py). Until a run
# starts, one that prints nothing and has no timer.
TRACKER = bench_status.Tracker(interval=0, quiet=True)
# -q: no progress or informational lines; warnings, errors and the results
# stay.
QUIET = False


def info(message: str) -> None:
    """An informational line on stderr, which -q leaves out."""
    if not QUIET:
        print(message, file=sys.stderr)


def cache_use_summary() -> str | None:
    """`cache: s 12 hit / 3 made, ...` for the kinds this process used."""
    stages = sorted({stage for stage, _hit in CACHE_USES})
    if not stages:
        return None
    return "cache: " + ", ".join(
        f"{stage} {CACHE_USES[stage, True]} hit / {CACHE_USES[stage, False]} made"
        for stage in stages
    )


@dataclass(slots=True)
class ArtifactStore:
    """Cache entries under `data/`, one file each, named by the hash of
    everything that decides their content: `<hash>.<stage>`.

    An entry is written under a temporary name in the same directory and
    moved into place by `os.replace()` once complete, so neither a reader
    nor a run that was killed half-way ever finds part of one, and no lock
    is needed: processes that make the same entry at once make the same
    content, and the last rename wins. A missing file is a miss. A run reads
    an entry through a hard link in its own directory (`pin`), which
    eviction cannot take away; every use sets the entry's modification
    time, the last use eviction goes by. A kind whose artifact is several
    files is one tar file (`archive()`), unpacked into each run that uses
    it, or once into a tree that runs link (`link_tree()`; bench_cache;
    doc/bench.md, "Cache keys" and "Eviction").
    """

    root: Path

    @property
    def data(self) -> Path:
        return self.root / "data"

    def path(self, stage: str, key: object) -> Path:
        return self.data / f"{digest([stage, key])}.{stage}"

    @contextmanager
    def file(
        self,
        stage: str,
        key: object,
        *,
        pin: Path | None = None,
        refresh: bool = False,
        valid: Callable[[Path], bool] | None = None,
    ) -> Iterator[tuple[Path, bool]]:
        """The entry of `stage` and `key` as `(path, True)` if it exists and
        `valid` (by default anything) accepts it; otherwise `(temporary,
        False)`: write the entry there, and it is published when the block
        ends without an error. With `pin`, `path` is that private link of
        the entry, made for a miss too. `refresh` makes it again."""
        self.data.mkdir(parents=True, exist_ok=True)
        final = self.path(stage, key)
        if not refresh:
            if pin is not None:
                found = bench_cache.pin(final, pin)
                path = pin
            else:
                found = final.exists()
                path = final
                bench_cache.touch(final)
            if found and (valid is None or valid(path)):
                count_use(stage, True)
                yield path, True
                return
        count_use(stage, False)
        temporary = bench_cache.temporary_name(final)
        try:
            yield temporary, False
            if not temporary.is_file():
                raise RuntimeError(f"{stage}: the entry was not written")
            if pin is not None:
                bench_cache.pin(temporary, pin)
            os.replace(temporary, final)
        finally:
            temporary.unlink(missing_ok=True)

    @contextmanager
    def archive(
        self, stage: str, key: object, unpacked: Path
    ) -> Iterator[tuple[Path, bool]]:
        """An entry of several files, kept as one tar file: `(unpacked,
        True)` with the entry's files unpacked there, or `(unpacked, False)`
        with `unpacked` empty, for the files to make, which are packed into
        the entry when the block ends without an error. `unpacked` is a
        private directory of the run; whatever was there goes."""
        if unpacked.exists():
            shutil.rmtree(unpacked)
        unpacked.mkdir(parents=True)
        final = self.path(stage, key)
        try:
            with tarfile.open(final) as archive:
                archive.extractall(unpacked, filter="data")
        except FileNotFoundError:
            pass
        else:
            bench_cache.touch(final)
            count_use(stage, True)
            yield unpacked, True
            return
        with self.file(stage, key, refresh=True) as (path, _reused):
            yield unpacked, False
            with tarfile.open(path, "w") as archive:
                for item in sorted(unpacked.rglob("*")):
                    if item.is_file() and not item.is_symlink():
                        archive.add(item, str(item.relative_to(unpacked)))

    def link_tree(
        self,
        stage: str,
        key: object,
        unpacked: Path,
        prepare: Callable[[Path], None] | None = None,
    ) -> bool:
        """Hard-link the files of the archive entry of `stage` and `key`
        into `unpacked`, a private directory of the run, from the entry's
        tree: `<hash>.<stage without .tar>.tree`, a directory entry unpacked
        from the archive by its first use, which then gives it to `prepare`
        before renaming it into place. Runs that link one tree share its
        files, and eviction cannot take a run's links away. False, with
        `unpacked` removed, if there is no archive or its tree went while
        linking it."""
        tree = self.path(stage.removesuffix(".tar") + ".tree", key)
        if tree.is_dir():
            bench_cache.touch(tree)
        else:
            archive = self.path(stage, key)
            temporary = bench_cache.temporary_name(tree)
            try:
                with tarfile.open(archive) as entry:
                    entry.extractall(temporary, filter="data")
                bench_cache.touch(archive)
                if prepare is not None:
                    prepare(temporary)
                # Another process may have been first: its tree is the same.
                with contextlib.suppress(OSError):
                    temporary.rename(tree)
            except FileNotFoundError:
                return False
            finally:
                shutil.rmtree(temporary, ignore_errors=True)
        if unpacked.exists():
            shutil.rmtree(unpacked)
        try:
            shutil.copytree(tree, unpacked, symlinks=True, copy_function=_link_file)
        except (FileNotFoundError, shutil.Error):
            shutil.rmtree(unpacked, ignore_errors=True)
            return False
        return True


def _link_file(source: str, target: str) -> None:
    """A hard link, or a copy where the file system has none."""
    try:
        os.link(source, target)
    except FileNotFoundError:
        raise
    except OSError:
        shutil.copy2(source, target)


# ------------------------------------------------------------ benchmark set


ENTRY_KEYS = {
    "path",
    "args",
    "stdin",
    "untimed",
    "spread",
    "flags",
    "skipped",
    "layout_sensitive",
    "code_size",
    "target",
    "suite_settings",
    "profile_processes",
    "environment",
    "pgo_train",
}
CODE_SIZES = ("small", "medium")


def entry_environment(entry: dict[str, object]) -> tuple[tuple[str, str], ...]:
    value = entry.get("environment", {})
    if not isinstance(value, dict):
        fail("environment is a table of valid variable names and string values")
    result: list[tuple[str, str]] = []
    for key, item in value.items():
        if (
            not isinstance(key, str)
            or re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key) is None
            or not isinstance(item, str)
            or "\0" in item
        ):
            fail("environment is a table of valid variable names and string values")
        result.append((key, item))
    return tuple(sorted(result))


def execution_environment(benchmark: Benchmark) -> dict[str, str]:
    """Explicit workload overrides apply to native, timed and profiled runs."""
    return {**BENCHMARK_ENV, **dict(benchmark.environment)}


def process_profile_hint(entry: dict[str, object]) -> bool:
    value = entry.get("profile_processes", False)
    if not isinstance(value, bool):
        fail("profile_processes is true or false")
    return value


# What a suite's old `timed = false` says, where that spelling still counts.
LEGACY_UNTIMED = "its suite says timed = false, without a reason"


def untimed_reason(
    where: str, entry: dict[str, object], *, legacy: bool = False
) -> str | None:
    """Why perf does not time the program of `entry`, its `untimed = "why"`,
    or None for one that is timed; `untimed = false` says so explicitly,
    for a bench.toml that overrides a workload's own metadata. `timed`,
    which said the same without a reason, is an error, except with
    `legacy` in the metadata of external suites, which may be older than
    this."""
    if "timed" in entry:
        if not legacy:
            fail(f'{where}: timed is gone; give the reason, untimed = "why"')
        if "untimed" in entry:
            fail(f"{where}: timed and untimed together; keep untimed")
        if not isinstance(entry["timed"], bool):
            fail(f"{where}: timed is true or false")
        return None if entry["timed"] else LEGACY_UNTIMED
    reason = entry.get("untimed")
    if reason is None or reason is False:
        return None
    if not isinstance(reason, str) or not reason.strip():
        fail(f'{where}: untimed is the reason, a string (or false for "timed")')
    return reason


def spread_note(where: str, entry: dict[str, object]) -> str | None:
    """An entry's `spread = "what and why"`, the note on how its cycles
    vary between runs of one binary."""
    note = entry.get("spread")
    if note is None:
        return None
    if not isinstance(note, str) or not note.strip():
        fail(f"{where}: spread is a note, a string")
    return note


def describe_spread(benchmarks: list[Benchmark]) -> list[str]:
    """What a timing run says about the timed programs whose cycles are
    known to vary between runs."""
    return [
        f"spread between runs: {benchmark.name}: {benchmark.spread}"
        for benchmark in benchmarks
        if benchmark.timed and benchmark.spread is not None
    ]


def describe_untimed(benchmarks: list[Benchmark]) -> list[str]:
    """What a run that asked for timing says about the programs it does not
    time: one line for each reason, with the programs' names where they are
    few."""
    reasons: dict[str, list[str]] = {}
    for benchmark in benchmarks:
        if benchmark.untimed is not None:
            reasons.setdefault(benchmark.untimed, []).append(benchmark.name)
    lines = []
    for reason, names in reasons.items():
        who = ", ".join(names) if len(names) <= 4 else f"{len(names)} programs"
        lines.append(f"not timed: {who}: {reason}")
    return lines


def suite_benchmark(
    suite: Path, relative: str, entry: dict[str, object] | None = None
) -> Benchmark:
    """A test-suite program, with the options of its scripts/benchmarks.toml
    entry: `args`, `stdin = { numbers = N }`, `untimed`, `flags`, `skipped`
    and `layout_sensitive`. `suite_settings` uses CMake's sources, flags,
    runtime data and lit output check instead of the raw-source defaults.
    A program without an entry was never measured for layout sensitivity."""
    layout_sensitive: bool | None = None
    if entry is not None:
        marked = entry.get("layout_sensitive", False)
        if not isinstance(marked, bool):
            fail(f"{relative}: layout_sensitive is true or false")
        layout_sensitive = marked
    entry = entry or {}
    unknown = set(entry) - ENTRY_KEYS - {"timed"}
    if unknown:
        fail(f"{relative}: unknown keys {', '.join(sorted(unknown))}")
    source = suite / "SingleSource" / "Benchmarks" / relative
    if source.is_dir():
        # Polybench keeps each program in a directory of its own.
        fail(f"{relative}: a SingleSource directory, name its source file")
    if not source.exists():
        fail(f"no such benchmark: {source}")
    name = relative.rsplit(".", 1)[0]
    args = entry.get("args", [])
    flags = entry.get("flags", [])
    stdin = entry.get("stdin", {})
    untimed = untimed_reason(relative, entry)
    if not isinstance(args, list) or not isinstance(flags, list):
        fail(f"{relative}: args and flags are lists of strings")
    if not isinstance(stdin, dict) or set(stdin) - {"numbers"}:
        fail(f"{relative}: stdin is {{ numbers = N }}")
    skipped = entry.get("skipped")
    if skipped is not None and not isinstance(skipped, str):
        fail(f"{relative}: skipped is the reason, a string")
    numbers = stdin.get("numbers", 0)
    if not isinstance(numbers, int):
        fail(f"{relative}: stdin numbers is a count")
    code_size = str(entry.get("code_size", "small"))
    if code_size not in CODE_SIZES:
        fail(f"{relative}: code_size is one of {', '.join(CODE_SIZES)}")
    if args:
        name += "@" + "_".join(str(arg) for arg in args)
    if numbers:
        name += f"@stdin{numbers}"
    suite_settings = entry.get("suite_settings", False)
    if not isinstance(suite_settings, bool):
        fail(f"{relative}: suite_settings is true or false")
    if suite_settings:
        if args or flags or numbers:
            fail(f"{relative}: suite_settings cannot override args, flags or stdin")
        benchmark = multisource_benchmark(
            suite,
            str(source.parent.relative_to(suite)),
            {
                **entry,
                "target": entry.get("target", source.stem),
                "code_size": code_size,
                "profile_processes": process_profile_hint(entry),
            },
        )
        benchmark.name = name
        benchmark.source = source
        return benchmark
    benchmark = Benchmark(
        name=name,
        source=source,
        flags=tuple(str(flag) for flag in flags),
        args=tuple(str(arg) for arg in args),
        environment=entry_environment(entry),
        numbers=numbers,
        untimed=untimed,
        spread=spread_note(relative, entry),
        profile_processes=process_profile_hint(entry),
        skipped=skipped,
        layout_sensitive=layout_sensitive,
        code_size=code_size,
        pgo_train=pgo_train_choice(relative, entry),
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


def suite_build(suite: Path) -> Path:
    """Configure shared CMake inputs under their own short artifact lock.

    The one cache entry that is a directory: CMake records its own path in
    the build, which therefore cannot be made elsewhere and renamed into
    place. It is configured in place under the lock, and complete once
    `.configured` exists, which is made last; a build without it is
    configured again (doc/bench.md, "Cache keys")."""
    with file_lock(SUITE_BUILD.with_name(SUITE_BUILD.name + ".lock")):
        build = _configure_suite(suite)
        bench_cache.touch(build)
        return build


# What the llvm-test-suite's build runs: CMake configures it, Ninja builds
# fpcmp and each program's generated inputs (Benchmark.setup), and tclsh
# generates sqlite3's input. Make builds a writable external build that CMake
# configured for Makefiles. Each comes from the shell's PATH where it has
# one, else from the root flake's package named here.
BUILD_TOOL_PACKAGES = {
    "cmake": toolchain.BUILD_TOOLS_PACKAGE,
    "ninja": toolchain.BUILD_TOOLS_PACKAGE,
    "tclsh": toolchain.BUILD_TOOLS_PACKAGE,
    "make": toolchain.MAKE_PACKAGE,
}
SUITE_TOOLS = ("cmake", "ninja", "tclsh")
# The environment the build tools run in: CLANG_ENV, with the bin
# directories of the flake packages that supply missing tools appended to
# PATH (configure_build_tools()); None while it is CLANG_ENV itself. A tool
# on the shell's PATH still wins, and clang is still the toolchain's. No
# compiler runs in it, so no IR, assembly or perf key sees it.
BUILD_ENV: dict[str, str] | None = None


def build_env() -> dict[str, str]:
    return CLANG_ENV if BUILD_ENV is None else BUILD_ENV


def build_tool(tool: str) -> str | None:
    """The path of `tool` where the build tools run, or None."""
    return shutil.which(tool, path=build_env().get("PATH"))


def missing_tools(tools: Collection[str]) -> list[str]:
    return sorted({tool for tool in tools if build_tool(tool) is None})


def configure_build_tools(tools: Collection[str], state: Path) -> None:
    """Make `tools` available to the build: those PATH lacks come from the
    flake packages of BUILD_TOOL_PACKAGES, built once per `state` like the
    toolchains. Without Nix, a missing tool stays missing, and
    require_tools() says so."""
    global BUILD_ENV
    packages = sorted(
        {
            BUILD_TOOL_PACKAGES[tool]
            for tool in missing_tools(tools)
            if tool in BUILD_TOOL_PACKAGES
        }
    )
    directories = []
    for package in packages:
        try:
            directories.append(
                str(toolchain.flake_package(package, state=state) / "bin")
            )
        except toolchain.ToolchainError as error:
            print(f"warning: {error}", file=sys.stderr)
    if directories:
        environment = build_env()
        BUILD_ENV = {
            **environment,
            "PATH": os.pathsep.join(
                filter(None, (environment.get("PATH"), *directories))
            ),
        }
        info(f"build tools: {', '.join(packages)} of the flake")


def require_tools(tools: Collection[str], purpose: str) -> None:
    """Fail before any work when `tools` are missing, instead of failing
    every program's setup one by one."""
    if missing := missing_tools(tools):
        names = ", ".join(missing)
        fail(
            f"{names} not found on PATH, needed {purpose}, and the root "
            f"flake did not provide them (see the warnings above)"
        )


def run_tools(args: argparse.Namespace) -> dict[str, str]:
    """The system tools the run executes, by what needs each. The flake does
    not supply them: util-linux's belong to the host, and perf has to suit
    its kernel; perf's and valgrind's paths and versions key their entries."""
    if args.no_run:
        return {}
    tools = {"prlimit": "to run the programs without core dumps (util-linux)"}
    if args.events:
        tools["perf"] = "for timing (--events; -e '' counts instructions only)"
        tools["taskset"] = "to pin timed runs (util-linux)"
    if args.callgrind and args.profiler == "callgrind":
        tools["valgrind"] = "by --profiler callgrind"
    if args.pgo == "train":
        tools["setarch"] = "to train --pgo without address randomization"
    return tools


def host_tool(tool: str) -> str | None:
    """Where the run finds `tool`: on the shell's PATH for HOST_TOOLS and
    with --host-path, else in the flake's bench-path; tests replace this
    lookup."""
    if tool in HOST_TOOLS or TOOL_PATH["store"] is None:
        return shutil.which(tool)
    return shutil.which(tool, path=str(Path(TOOL_PATH["store"]) / "bin"))


def require_run_tools(args: argparse.Namespace) -> None:
    """Fail before any work, naming every tool the run would need and lacks."""
    missing = [
        f"{tool}, needed {purpose}, on {tool_place(tool)}"
        for tool, purpose in run_tools(args).items()
        if host_tool(tool) is None
    ]
    if missing:
        fail("not found:\n  " + "\n  ".join(missing))


def tool_place(tool: str) -> str:
    """Where `tool` is looked for, to say where it was missing."""
    if tool in HOST_TOOLS or TOOL_PATH["store"] is None:
        return "the shell's PATH"
    return f"the flake's {toolchain.PATH_PACKAGE} ({TOOL_PATH['store']})"


def needs_tclsh(benchmark: Benchmark) -> bool:
    """Whether the suite generates the program's input with a Tcl script, as
    sqlite3's CMakeLists.txt does with TCL_TCLSH."""
    if benchmark.external_build is not None or benchmark.source.suffix == ".ll":
        return False
    directory = (
        benchmark.source if benchmark.source.is_dir() else benchmark.source.parent
    )
    lists = directory / "CMakeLists.txt"
    return lists.is_file() and "TCL_TCLSH" in lists.read_text(
        encoding="utf-8", errors="replace"
    )


def setup_tools(benchmark: Benchmark) -> set[str]:
    """The tools the setup of `benchmark` runs: the first command of its
    setup step, the generator a writable external build was configured
    with, and tclsh where the suite's configuration needs it."""
    tools = {shlex.split(benchmark.setup)[0]} if benchmark.setup else set()
    build = benchmark.external_build
    if benchmark.setup and build is not None:
        tools.add("ninja" if (build / "build.ninja").exists() else "make")
    if needs_tclsh(benchmark):
        tools.add("tclsh")
    return tools


def require_setup_tools(benchmarks: list[Benchmark], state: Path) -> None:
    for tool in sorted({tool for b in benchmarks for tool in setup_tools(b)}):
        configure_build_tools((tool,), state)
        users = sorted(b.name for b in benchmarks if tool in setup_tools(b))
        require_tools((tool,), f"by the setup of {', '.join(users[:5])}")


def _configure_suite(
    suite: Path,
    build: Path | None = None,
    *,
    benchmarking_only: bool = False,
    small: bool = False,
) -> Path:
    """The test suite configured with CMake in build, with its `fpcmp`
    built: configuring writes the compilation database and a lit test per
    program, including SingleSource entries using `suite_settings`.
    `small` configures SMALL_PROBLEM_SIZE, whose lit tests name the smaller
    inputs --pgo trains with; its compile commands are never used."""
    build = build or SUITE_BUILD
    if not (build / ".configured").exists():
        build.mkdir(parents=True, exist_ok=True)
        result = run(
            [
                "cmake",
                "-G",
                "Ninja",
                "-DCMAKE_C_COMPILER=clang",
                "-DCMAKE_CXX_COMPILER=clang++",
                "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
                "-DTEST_SUITE_SUBDIRS=SingleSource/Benchmarks;MultiSource",
                "-DTEST_SUITE_COLLECT_CODE_SIZE=OFF",
                "-DTEST_SUITE_BENCHMARKING_ONLY="
                + ("ON" if benchmarking_only else "OFF"),
                *(["-DSMALL_PROBLEM_SIZE=ON"] if small else []),
                # sqlite3 generates its input with Tcl.
                *([f"-DTCL_TCLSH={tclsh}"] if (tclsh := build_tool("tclsh")) else []),
                "-C",
                str(suite / "cmake" / "caches" / "O3.cmake"),
                str(suite),
            ],
            cwd=build,
            env=build_env(),
        )
        if result.returncode:
            fail(f"configuring the test suite: {result.stdout[-300:]}")
    if not all(
        (build / "tools" / name).exists()
        for name in ("fpcmp-target", "HashProgramOutput.sh")
    ):
        result = run(
            ["ninja", "fpcmp-target", "build-HashProgramOutput.sh"],
            cwd=build,
            env=build_env(),
        )
        if result.returncode:
            fail(f"building fpcmp: {result.stdout[-300:]}")
    (build / ".configured").touch()
    return build


@functools.cache
def _compile_commands(build: Path) -> dict[str, list[Unit]]:
    """The translation units of each program, by the directory of its object
    files (`.../CMakeFiles/TARGET.dir`), with the flags the suite records
    that change the code: defines, include paths, language options, and
    the warnings it keeps from being errors."""
    entries = json.loads((build / "compile_commands.json").read_text("utf-8"))
    units: dict[str, list[Unit]] = {}
    for entry in entries:
        words = entry.get("arguments") or shlex.split(entry["command"])
        # Skip the suite's `timeit --summary FILE` in front of the compiler.
        start = next(
            (
                i
                for i, word in enumerate(words)
                if re.fullmatch(
                    r"(?:clang(?:\+\+)?|gcc|g\+\+|cc|c\+\+)(?:-\d+)?", Path(word).name
                )
            ),
            None,
        )
        if start is None:
            fail(f"{build}: unrecognized compiler in command for {entry['file']}")
        directory = (build / entry["directory"]).resolve()
        output_name = entry.get("output")
        if output_name is None:
            if "-o" not in words:
                fail(f"{build}: compile command has no output: {entry['file']}")
            output_name = words[words.index("-o") + 1]
        flags: list[str] = []
        words = words[start + 1 :]
        index = 0
        while index < len(words):
            word = words[index]
            index += 1
            if word in ("-o", "-MF", "-MT", "-MQ", "--summary"):
                index += 1
            elif (
                word in ("-c", "-MD", "-MMD", "-w")
                or word == entry["file"]
                or word.startswith(("-O", "-Werror"))
            ):
                # Errors relaxed with -Wno-error stay: 7zip does not compile
                # without -Wno-error=narrowing.
                continue
            elif word.startswith("-I"):
                include = word[2:] or words[(index := index + 1) - 1]
                flags.append("-I" + str((directory / include).resolve()))
            elif word in (
                "-include",
                "-isystem",
                "-iquote",
                "-idirafter",
                "-imacros",
                "-isysroot",
            ):
                flags += [word, str((directory / words[index]).resolve())]
                index += 1
            elif word in ("-D", "-U", "-x", "-target", "--sysroot"):
                flags += [word, words[index]]
                index += 1
            elif word.startswith("-"):
                flags.append(word)
        output = Path(output_name)
        key = str(output.parent if output.is_absolute() else directory / output.parent)
        while not key.endswith(".dir"):
            parent = str(Path(key).parent)
            if parent == key:
                fail(f"{build}: object is not under CMakeFiles/TARGET.dir: {output}")
            key = parent
        units.setdefault(key, []).append(
            Unit((directory / entry["file"]).resolve(), tuple(flags))
        )
    return units


@functools.cache
def _link_steps(build: Path) -> dict[str, tuple[tuple[str, ...], str | None]]:
    """The libraries each program links, by its path in the build, and the
    shell command the build runs after linking it: the links or copies of
    its data files and reference output into its directory."""
    steps: dict[str, tuple[tuple[str, ...], str | None]] = {}
    target = None
    if not (build / "build.ninja").exists():
        return steps
    for line in (build / "build.ninja").read_text("utf-8").splitlines():
        match = re.match(r"build (\S+): C(XX)?_EXECUTABLE_LINKER", line)
        if match:
            target = match.group(1)
            steps[target] = ((), None)
        elif target and line.startswith("  LINK_LIBRARIES = "):
            libraries = tuple(line.split("=", 1)[1].split())
            steps[target] = (libraries, steps[target][1])
        elif target and line.startswith("  POST_BUILD = "):
            command = line.split("=", 1)[1].strip()
            steps[target] = (steps[target][0], None if command == ":" else command)
        elif not line.startswith("  "):
            target = None
    return steps


def multisource_benchmark(
    suite: Path, relative: str, entry: dict[str, object]
) -> Benchmark:
    """A configured program, a directory under the suite with a lit test in
    the configured build: its sources and flags from the compilation
    database, how it runs from the test's RUN line, and how its output is
    checked from its VERIFY lines. `target` names the program where the
    directory has several."""
    unknown = set(entry) - ENTRY_KEYS - {"timed"}
    if unknown:
        fail(f"{relative}: unknown keys {', '.join(sorted(unknown))}")
    return configured_benchmark(suite_build(suite), suite / relative, relative, entry)


def configured_benchmark(
    build: Path, source: Path, relative: str, entry: dict[str, object]
) -> Benchmark:
    """Read a legacy suite program from an already configured build directory."""
    directory = build / relative
    tests = sorted(directory.glob("*.test"))
    target = entry.get("target")
    if target is None:
        if len(tests) != 1:
            fail(f"{relative}: {len(tests)} programs, name one as target")
        test = tests[0]
    else:
        test = directory / f"{target}.test"
        if not test.exists():
            fail(f"{relative}: no program {target}")
    program = test.stem
    run_line = ""
    fpcmp: tuple[str, ...] | None = None
    fpcmp_tool = None
    reference = None
    hash_output = False
    verified = False
    for line in test.read_text("utf-8").splitlines():
        kind, _, command = line.partition(":")
        verified = verified or kind == "VERIFY"
        if kind == "RUN":
            run_line = command
        elif kind == "VERIFY" and "HashProgramOutput.sh" in command:
            hash_output = True
        elif kind == "VERIFY" and "fpcmp" in command:
            words = shlex.split(command)
            fpcmp = tuple(words[1 : words.index("%o")])
            fpcmp_tool = Path(
                words[0]
                .replace("%b", str(build / "tools"))
                .replace("%S", str(directory))
            )
            reference = directory / words[-1].replace("%S/", "")
    # `cd %S ; %S/PROGRAM ARGS [< INPUT]`
    words = shlex.split(run_line.split(";", 1)[1].replace("%S", "."))
    stdin = None
    if "<" in words:
        stdin = words[words.index("<") + 1]
        words = words[: words.index("<")]
    units = _compile_commands(build).get(
        str(directory / "CMakeFiles" / f"{program}.dir"), []
    )
    if not units:
        fail(f"{relative}: no sources of {program} in the compilation database")
    name = relative if program == Path(relative).name else f"{relative}/{program}"
    code_size = str(entry.get("code_size", "medium"))
    if code_size not in CODE_SIZES:
        fail(f"{relative}: code_size is one of {', '.join(CODE_SIZES)}")
    untimed = untimed_reason(relative, entry)
    skipped = entry.get("skipped")
    marked = entry.get("layout_sensitive")
    if not (skipped is None or isinstance(skipped, str)):
        fail(f"{relative}: skipped is the reason, a string")
    libraries, post_build = _link_steps(build).get(f"{relative}/{program}", ((), None))
    # What the program's build depends on besides its objects, such as
    # generated inputs, and then its data files.
    setup = shlex.join(
        ["ninja", "-C", str(build), f"cmake_object_order_depends_target_{program}"]
    )
    if post_build:
        setup += f" && {post_build}"
    return Benchmark(
        name=name,
        source=source,
        args=tuple(words[1:]),
        environment=entry_environment(entry),
        # Where the suite runs it, with the data its build links there.
        workdir=directory,
        setup=setup,
        setup_lock=build.with_suffix(".suite_build.lock"),
        stdin=directory / stdin if stdin else None,
        reference=reference,
        untimed=untimed,
        spread=spread_note(relative, entry),
        profile_processes=process_profile_hint(entry),
        skipped=skipped,
        layout_sensitive=marked if isinstance(marked, bool) else None,
        code_size=code_size,
        multi_units=tuple(units),
        libraries=libraries,
        fpcmp=fpcmp,
        fpcmp_tool=fpcmp_tool,
        hash_output=hash_output,
        exit_status_only=not verified,
        lit_test=test,
        pgo_train=pgo_train_choice(relative, entry),
    )


def benchmark_directory(benchmark: Benchmark) -> str:
    """Keep readable work paths without aliasing slash and underscore names."""
    name = benchmark.name.replace("/", "_")
    if benchmark.external_build is not None:
        name += "-" + digest((str(benchmark.external_build), benchmark.name))[:16]
    return name


def external_path(word: str, test: Path, build: Path, cwd: Path) -> str:
    """Expand lit paths before shell-free execution; leave temporary names symbolic."""
    word = word.replace("%S", str(test.parent)).replace("%b", str(build / "tools"))
    if word in ("%o", "%t"):
        return word
    if "%" in word:
        fail(f"{test}: unsupported substitution in {word}")
    return os.path.abspath(cwd / word)


def external_verification(
    lines: list[str], test: Path, build: Path, cwd: Path
) -> tuple[tuple[tuple[str, ...], ...], tuple[Path, ...]]:
    """Accept comparisons and explicit zstd decompression, never arbitrary shell."""
    commands: list[tuple[str, ...]] = []
    inputs: list[Path] = []
    temporary = False
    compared = False
    for line in lines:
        words = shlex.split(line)
        if not words:
            fail(f"{test}: empty VERIFY")
        tool = words[0].replace("%b", str(build / "tools"))
        name = Path(tool).name
        if name in ("diff", "fpcmp", "fpcmp-target"):
            if len(words) < 3:
                fail(f"{test}: VERIFY comparison needs two files")
            options = words[1:-2]
            if name == "diff" and options not in ([], ["--strip-trailing-cr"]):
                fail(f"{test}: diff supports only --strip-trailing-cr")
            if name != "diff":
                if len(options) % 2 or any(
                    options[i] not in ("-r", "-a") for i in range(0, len(options), 2)
                ):
                    fail(f"{test}: fpcmp supports -r RELATIVE and -a ABSOLUTE")
                try:
                    for value in options[1::2]:
                        float(value)
                except ValueError:
                    fail(f"{test}: fpcmp tolerance must be a number")
            left, right = (external_path(w, test, build, cwd) for w in words[-2:])
            reference, output = (right, left) if left == "%o" else (left, right)
            if reference == "%o" or (reference == "%t" and not temporary):
                fail(f"{test}: VERIFY needs a reference or a previously generated %t")
            if reference == output:
                fail(f"{test}: reference and output must differ")
            if reference != "%t":
                inputs.append(Path(reference))
            if output != "%o" and (
                output == "%t" or not Path(output).is_relative_to(cwd)
            ):
                fail(
                    f"{test}: compared output must be %o or a file in the RUN directory"
                )
            commands.append((tool, *options, left, right))
            compared = True
        elif name == "zstd":
            # One explicit form keeps reference dependencies and writes unambiguous.
            if (
                len(words) != 8 or words[1:7] != ["-d", "-f", "-q", "-o", "%t", "--"]
            ) and (len(words) != 7 or words[1:6] != ["-d", "-f", "-q", "-o", "%t"]):
                fail(f"{test}: use VERIFY: zstd -d -f -q -o %t REF.zst")
            reference = external_path(words[-1], test, build, cwd)
            if reference in ("%o", "%t"):
                fail(f"{test}: decompression needs a reference file")
            inputs.append(Path(reference))
            commands.append((tool, "-d", "-f", "-q", "-o", "%t", "--", reference))
            temporary = True
        else:
            fail(f"{test}: unsupported VERIFY tool {tool}")
    if commands and not compared:
        fail(f"{test}: VERIFY needs a diff or fpcmp comparison")
    return tuple(commands), tuple(dict.fromkeys(inputs))


def validate_external_entry(test: Path, entry: dict[str, object]) -> None:
    """Validate workload metadata from BENCH lines or a bench.toml override."""
    unknown = set(entry) - ENTRY_KEYS - {"timed"}
    if unknown:
        fail(f"{test}: unknown keys {', '.join(sorted(unknown))}")
    entry_environment(entry)
    if set(entry) & {"args", "flags", "stdin", "suite_settings"}:
        fail(f"{test}: external args/stdin belong in RUN and flags in CMake")
    for key in ("layout_sensitive", "profile_processes"):
        if key in entry and not isinstance(entry[key], bool):
            fail(f"{test}: {key} is true or false")
    untimed_reason(str(test), entry, legacy=True)
    skipped = entry.get("skipped")
    if skipped is not None and not isinstance(skipped, str):
        fail(f"{test}: skipped is the reason, a string")
    size = str(entry.get("code_size", "medium"))
    if size not in CODE_SIZES:
        fail(f"{test}: code_size is one of {', '.join(CODE_SIZES)}")
    if "target" in entry:
        target = entry["target"]
        if not isinstance(target, str) or not target or Path(target).name != target:
            fail(f"{test}: target must be a CMake target name")
    if "pgo_train" in entry:
        external_pgo_train(test, entry["pgo_train"])


def external_pgo_train(test: Path, value: object) -> tuple[str, tuple[Path, ...]]:
    """An external workload's `pgo_train`: auto, same, or the file name of
    a .test beside it or a list of them, its training workloads, which
    `auto` then means. They may include the workload itself, as SPEC's
    train inputs do, even alone (403.gcc has one train input), which flags
    it as trained on its measured input."""
    if value in ("auto", "same"):
        return str(value), ()
    names = value if isinstance(value, list) else [value]
    if not names or not all(
        isinstance(name, str) and Path(name).name == name and name.endswith(".test")
        for name in names
    ):
        fail(f"{test}: pgo_train is auto, same, or the names of .test files beside it")
    trainings = tuple(test.parent / str(name) for name in names)
    missing = [path.name for path in trainings if not path.is_file()]
    if missing or len(set(trainings)) != len(trainings):
        listed = ", ".join(map(str, names))
        fail(f"{test}: pgo_train names missing or repeated workloads: {listed}")
    return "auto", trainings


def external_benchmark(
    build: Path, prefix: str, test: Path, entry: dict[str, object]
) -> Benchmark:
    """One external workload; .test owns its invocation and metadata defaults."""
    runs, verifies = [], []
    metadata_lines = []
    exit_status_only = False
    for line in test.read_text("utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line == "VERIFY-EXIT-STATUS":
            if exit_status_only:
                fail(f"{test}: duplicate VERIFY-EXIT-STATUS")
            exit_status_only = True
            continue
        kind, separator, command = line.partition(":")
        if not separator or kind not in ("RUN", "VERIFY", "BENCH"):
            fail(f"{test}: expected RUN:, VERIFY:, BENCH: or VERIFY-EXIT-STATUS")
        if kind == "BENCH":
            if not command.strip():
                fail(f"{test}: empty BENCH metadata")
            metadata_lines.append(command.strip())
        else:
            (runs if kind == "RUN" else verifies).append(command)
    if exit_status_only and verifies:
        fail(f"{test}: VERIFY-EXIT-STATUS cannot be combined with VERIFY:")
    try:
        metadata = tomllib.loads("\n".join(metadata_lines))
    except tomllib.TOMLDecodeError as error:
        fail(f"{test}: invalid BENCH metadata: {error}")
    if "path" in metadata:
        fail(f"{test}: BENCH metadata cannot change its test path")
    # Validate both layers before merging, so overrides cannot hide bad metadata.
    validate_external_entry(test, metadata)
    validate_external_entry(test, entry)
    entry = {**metadata, **entry}
    skipped = entry.get("skipped")
    assert skipped is None or isinstance(skipped, str)
    if len(runs) != 1:
        fail(f"{test}: expected exactly one RUN line")
    lexer = shlex.shlex(runs[0], posix=True, punctuation_chars=";<>&|")
    lexer.whitespace_split = True
    words = list(lexer)
    if len(words) < 4 or words[0] != "cd" or words[2] != ";":
        fail(f"{test}: use RUN: cd %S[/subdir] ; %S/PROGRAM ARGS [< INPUT]")
    cwd = Path(external_path(words[1], test, build, test.parent))
    if not cwd.is_relative_to(test.parent):
        fail(f"{test}: RUN directory must be within %S")
    executable = Path(external_path(words[3], test, build, cwd))
    if not executable.is_relative_to(build):
        fail(f"{test}: executable must be within the build directory")
    args = words[4:]
    stdin = None
    if "<" in args:
        index = args.index("<")
        if index != len(args) - 2:
            fail(f"{test}: stdin redirection must end RUN")
        stdin = Path(external_path(args[-1], test, build, cwd))
        args = args[:index]
    if any(w in (";", "&&", "||", "|", ">", ">>", "&", "<") for w in args):
        fail(f"{test}: RUN supports arguments and optional stdin, not shell operators")
    args = [word.replace("%S", str(test.parent)) for word in args]
    target = entry.get("target", executable.name)
    if not isinstance(target, str) or not target or Path(target).name != target:
        fail(f"{test}: target must be a CMake target name")
    commands = _compile_commands(build)
    units = commands.get(str(executable.parent / "CMakeFiles" / f"{target}.dir"), [])
    if not units:
        # RUNTIME_OUTPUT_DIRECTORY may move the executable away from the
        # CMake directory owning its objects. CMake target names are unique.
        matches = [
            value
            for key, value in commands.items()
            if Path(key).name == f"{target}.dir"
        ]
        if len(matches) == 1:
            units = matches[0]
    if not units:
        fail(f"{test}: no unambiguous sources of {target} in the compilation database")
    libraries, _post_build = _link_steps(build).get(
        str(executable.relative_to(build)), ((), None)
    )
    libraries = tuple(
        str(build / library) if not library.startswith("-") else library
        for library in libraries
    )
    verify_commands, verify_inputs = external_verification(verifies, test, build, cwd)
    name = f"{prefix}/{test.relative_to(build).with_suffix('')}"
    if not verifies and not exit_status_only:
        print(
            f"warning: {name}: no VERIFY; checking exit status 0 only", file=sys.stderr
        )
    # Store outputs are fully prepared, even if they retain Ninja link metadata.
    setup = None
    if not read_only_directory(build) and (
        (build / "build.ninja").exists() or (build / "Makefile").exists()
    ):
        setup = shlex.join(["cmake", "--build", str(build), "--target", target])
    pgo_train, pgo_train_tests = external_pgo_train(
        test, entry.get("pgo_train", "auto")
    )
    return Benchmark(
        name=name,
        source=executable.parent,
        multi_units=tuple(units),
        args=tuple(args),
        environment=tuple(
            (key, value.replace("%S", str(test.parent)))
            for key, value in entry_environment(entry)
        ),
        stdin=stdin,
        workdir=cwd,
        libraries=libraries,
        setup=setup,
        setup_lock=build / ".bench.lock" if setup else None,
        external_build=build,
        verify_commands=verify_commands,
        verify_inputs=verify_inputs,
        exit_status_only=not verifies,
        untimed=untimed_reason(str(test), entry, legacy=True),
        spread=spread_note(str(test), entry),
        profile_processes=process_profile_hint(entry),
        skipped=skipped,
        layout_sensitive=(entry["layout_sensitive"] is True)
        if "layout_sensitive" in entry
        else None,
        code_size=str(entry.get("code_size", "medium")),
        pgo_train=pgo_train,
        pgo_train_tests=pgo_train_tests,
    )


def read_only_directory(directory: Path) -> bool:
    """Recognize immutable inputs even when running as root in a test environment."""
    return not directory.stat().st_mode & 0o222 or not os.access(directory, os.W_OK)


def external_flake_builds(specs: list[str]) -> list[str]:
    """Realize local locked flakes as external builds; surface Nix errors as SETUP."""
    builds = []
    for spec in specs:
        prefix, separator, source = spec.partition("=")
        source = source if separator else prefix
        directory, fragment, package = source.partition("#")
        package = package if fragment else "benchmark"
        # Explicit path refs work for a suite nested in this repository too;
        # implicit Git refs would look for the root flake instead.
        directory = directory.removeprefix("path:")
        path = Path(directory).expanduser().resolve()
        if not package or not (path / "flake.nix").is_file():
            fail(f"SETUP external flake {spec}: expected DIR[#PACKAGE] with flake.nix")
        if not (path / "flake.lock").is_file():
            fail(f"SETUP external flake {spec}: missing committed flake.lock")
        if separator and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", prefix):
            fail(f"SETUP external flake {spec}: invalid suite name {prefix}")
        info(f"building external flake: {path}#{package}")
        try:
            result = run(
                [
                    "nix",
                    "--extra-experimental-features",
                    "nix-command flakes",
                    "build",
                    "--no-link",
                    "--print-out-paths",
                    "--no-write-lock-file",
                    "--no-update-lock-file",
                    f"path:{path}#{package}",
                ],
                timeout=COMPILE_TIMEOUT,
                env=dict(os.environ),
            )
        except (OSError, RuntimeError) as error:
            fail(f"SETUP external flake {spec}: {error}")
        if result.returncode:
            tail = "\n".join(
                (result.stderr or result.stdout).strip().splitlines()[-20:]
            )
            fail(
                f"SETUP external flake {spec} (nix exited {result.returncode}):\n"
                f"{tail[-4000:]}"
            )
        outputs = result.stdout.strip().splitlines()
        if len(outputs) != 1 or not Path(outputs[0]).is_absolute():
            fail(f"SETUP external flake {spec}: expected one Nix output directory")
        build = Path(outputs[0]).resolve()
        if not (build / "compile_commands.json").is_file():
            fail(f"SETUP external flake {spec}: {build} has no compile_commands.json")
        builds.append(f"{prefix}={build}" if separator else str(build))
    return builds


def external_suite(spec: str) -> tuple[str, Path]:
    """The suite name and build directory of an external build
    `[NAME=]BUILD_DIR`; an unnamed build is named after its directory and a
    hash of its path."""
    prefix, separator, path = spec.partition("=")
    build = Path(path if separator else prefix).expanduser().resolve()
    return prefix if separator else f"{build.name}-{digest(str(build))[:8]}", build


def select_external(
    builds: list[str], specs: list[str], code_size: str | None
) -> tuple[list[Benchmark], list[str]]:
    """External-only defaults, with unmatched explicit names left for LLVM selection."""
    known: list[Benchmark] = []
    prefixes: set[str] = set()
    for spec in builds:
        prefix, build = external_suite(spec)
        if (
            not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", prefix)
            or prefix in prefixes
        ):
            fail(f"invalid or duplicate external suite name: {prefix}")
        prefixes.add(prefix)
        if not (build / "compile_commands.json").is_file():
            fail(f"{build}: missing compile_commands.json; configure the suite first")
        tests = sorted(
            parent / name
            for parent, _directories, files in build.walk(follow_symlinks=True)
            for name in files
            if name.endswith(".test")
        )
        if not tests:
            fail(f"{build}: no .test files")
        entries = (
            benchmark_entries(build / "bench.toml")
            if (build / "bench.toml").exists()
            else []
        )
        overrides: dict[str, dict[str, object]] = {}
        paths = {str(test.relative_to(build)) for test in tests}
        for entry in entries:
            path = str(entry["path"])
            if path not in paths or path in overrides:
                fail(f"{build}/bench.toml: unknown or duplicate test path {path}")
            overrides[path] = entry
        known.extend(
            external_benchmark(
                build, prefix, test, overrides.get(str(test.relative_to(build)), {})
            )
            for test in tests
        )
    if not specs:
        return [
            b
            for b in known
            if b.skipped is None and (code_size in (None, "all", b.code_size))
        ], []
    selected: list[Benchmark] = []
    remaining: list[str] = []
    for spec in specs:
        matches = [b for b in known if spec in (b.name, b.name.rsplit("/", 1)[-1])]
        if not matches:
            matches = [b for b in known if spec in b.name]
        if not matches:
            remaining.append(spec)
        selected.extend(b for b in matches if b not in selected)
    return selected, remaining


def remap_external_runtime(benchmark: Benchmark, source: Path, directory: Path) -> None:
    """Snapshot out-of-tree references and remap all paths to private inputs."""
    replacements = {str(source): str(directory)}
    benchmark.args = tuple(remap_external_word(w, replacements) for w in benchmark.args)
    benchmark.environment = tuple(
        (key, remap_external_word(value, replacements))
        for key, value in benchmark.environment
    )
    inputs = []
    for index, reference in enumerate(benchmark.verify_inputs):
        # Keep the oracle outside the writable runtime tree even if the suite
        # originally placed it beside the program's inputs.
        private = directory.parent / "references" / str(index) / reference.name
        private.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(reference, private)
        replacements[str(reference)] = str(private)
        inputs.append(private)
    benchmark.verify_inputs = tuple(inputs)
    benchmark.verify_commands = tuple(
        tuple(remap_external_word(w, replacements) for w in command)
        for command in benchmark.verify_commands
    )


def remap_external_word(word: str, replacements: dict[str, str]) -> str:
    if word.startswith("-") and "=" in word:
        option, _, value = word.partition("=")
        return option + "=" + remap_external_word(value, replacements)
    for old, new in sorted(replacements.items(), key=lambda item: -len(item[0])):
        if word == old or word.startswith(old + "/"):
            return new + word[len(old) :]
    return word


def check_external_output(benchmark: Benchmark, output: str) -> str | None:
    """Always require exit zero, then execute every explicit verification step."""
    raw, separator, status = output.rpartition("exit ")
    if not separator or status != "0\n":
        return "exit status " + (status.strip() if separator else "missing")
    if not benchmark.verify_commands:
        return (
            None
            if benchmark.exit_status_only
            else "external benchmark has no verification"
        )
    with tempfile.TemporaryDirectory(prefix="bench-verify-") as temporary:
        directory = Path(temporary)
        captured = directory / "stdout"
        captured.write_bytes(raw.encode("utf-8", errors="surrogateescape"))
        replacements = {"%o": str(captured), "%t": str(directory / "decompressed")}
        for command in benchmark.verify_commands:
            result = run(
                [replacements.get(w, w) for w in command],
                cwd=benchmark.run_directory,
                timeout=COMPILE_TIMEOUT,
            )
            if result.returncode:
                lines = (result.stderr + result.stdout).strip().splitlines()
                return f"VERIFY {Path(command[0]).name}: " + (
                    lines[0][:150] if lines else "failed"
                )
    return None


def external_source_key(units: tuple[Unit, ...], march: str) -> list[object]:
    """Hash sources and compiler-discovered includes, even outside version control."""
    result: list[object] = []
    for unit in units:
        paths = [unit.source]
        if unit.source.suffix != ".ll":
            command = [
                "clang++" if unit.is_cxx else "clang",
                *SUITE_FLAGS,
                *march_flags(march),
                *unit.flags,
                "-M",
                "-MT",
                "bench",
                str(unit.source),
            ]
            dependencies = run(command, timeout=COMPILE_TIMEOUT)
            if dependencies.returncode:
                raise RuntimeError(f"dependency scan: {dependencies.stderr[-300:]}")
            paths = [
                Path(p)
                for p in shlex.split(
                    dependencies.stdout.replace("\\\n", "").partition(":")[2]
                )
            ]
        result.append(
            (
                str(unit.source),
                unit.flags,
                [(str(path), file_hash(path)) for path in sorted(set(paths))],
            )
        )
    return result


def external_program_ir(
    build: Path, march: str, benchmark: Benchmark
) -> list[Path] | str:
    """The IR of each translation unit of an external program, one cache
    entry each, keyed by the contents of its source and of the headers
    clang reads for it."""
    try:
        store = ArtifactStore(build)
        result = []
        for unit in benchmark.units:
            key = {
                "build": str(benchmark.external_build),
                "sources": external_source_key((unit,), march),
                "compiler": tool_version("clang++" if unit.is_cxx else "clang"),
                "flags": SUITE_FLAGS,
                "march": march,
                "native_cpu": native_cpu(march),
                "environment": digest(tool_environment(CLANG_ENV)),
                "harness": code_identity(_unit_ir),
            }
            with store.file("ll", key) as (path, reused):
                if not reused:
                    _unit_ir(unit, path, march)
                    if external_source_key((unit,), march) != key["sources"]:
                        raise RuntimeError("external sources changed while building IR")
            result.append(store.path("ll", key))
        return result
    except (RuntimeError, OSError) as error:
        return str(error)


def external_ir_base(benchmark: Benchmark, march: str) -> dict[str, object]:
    """What the keys of an external program's whole-program IR start from,
    as `suite_ir_base()` does for the test suite: the build, the contents
    of every unit's source and headers (`external_source_key()`), the
    flags, the target and the compiler's environment. LTO modules,
    training profiles and profile-guided IR depend on every unit, so one
    base covers them all; a run scans the sources once per program."""
    return _external_ir_base(benchmark.external_build, benchmark.units, march)


@functools.cache
def _external_ir_base(
    build: Path | None, units: tuple[Unit, ...], march: str
) -> dict[str, object]:
    return {
        "build": str(build),
        "sources": external_source_key(units, march),
        "flags": SUITE_FLAGS,
        "march": march,
        "native_cpu": native_cpu(march),
        "environment": digest(tool_environment(CLANG_ENV)),
        "harness": code_identity(_unit_ir),
    }


# The units --lto and --pgo build from source: clang compiles them to
# bitcode or instruments them, which assembly or IR units do not allow.
WHOLE_PROGRAM_SUFFIXES = frozenset((".c", ".cc", ".cpp", ".cxx", ".C"))


def whole_program_refusal(benchmark: Benchmark, what: str) -> str | None:
    """Why `what` (--lto or --pgo) cannot build `benchmark` as a whole, or
    None: a unit that is not C or C++ source, such as an assembly file,
    cannot become bitcode or be instrumented, and leaving it out would
    measure another program."""
    others = [
        u.source.name
        for u in benchmark.units
        if u.source.suffix not in WHOLE_PROGRAM_SUFFIXES
    ]
    if not others:
        return None
    return f"{what} needs C or C++ units, not {', '.join(others[:5])}"


def external_variant_ir(
    benchmark: Benchmark,
    build: Path,
    march: str,
    lto: str,
    profile: PgoProfile | None,
) -> list[Path] | str:
    """The IR of an external program for --lto thin or full or with a
    profile (--pgo): the modules LTO makes (`_program_lto_ir()`) or the
    profile-annotated units (`_pgo_program_ir()`), keyed by
    `external_ir_base()`."""
    if refusal := whole_program_refusal(
        benchmark, f"--lto {lto}" if lto != "off" else "--pgo"
    ):
        return refusal
    try:
        base = external_ir_base(benchmark, march)
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        return str(error)
    store = ArtifactStore(build)
    if lto != "off":
        return _program_lto_ir(benchmark, store, base, march, lto, profile)
    assert profile is not None
    return _pgo_program_ir(benchmark, store, base, march, profile)


def external_identity(
    benchmark: Benchmark, profiles: dict[str, PgoProfile]
) -> tuple[object, ...]:
    """What makes two external workloads share their IR: the build, the
    units and the profile."""
    profile = profiles.get(benchmark.name)
    return (
        benchmark.external_build,
        benchmark.units,
        profile.sha256 if profile else None,
    )


def _external_ir(
    benchmark: Benchmark,
    build: Path,
    march: str,
    lto: str,
    profiles: dict[str, PgoProfile],
) -> list[Path] | str:
    profile = profiles.get(benchmark.name)
    if lto == "off" and profile is None:
        return external_program_ir(build, march, benchmark)
    return external_variant_ir(benchmark, build, march, lto, profile)


def prepare_external_ir(
    benchmarks: list[Benchmark],
    build: Path,
    march: str,
    jobs: int,
    lto: str = "off",
    profiles: dict[str, PgoProfile] | None = None,
) -> dict[str, list[Path] | str]:
    """Compile each executable once, sharing it among its .test workloads,
    and under --pgo among those with the same profile. Without --lto or a
    profile every unit is an entry of its own (`external_program_ir()`);
    otherwise `external_variant_ir()` makes the program's IR."""
    profiles = profiles or {}
    unique = {external_identity(b, profiles): b for b in benchmarks}
    compile_program = functools.partial(
        _external_ir, build=build, march=march, lto=lto, profiles=profiles
    )
    TRACKER.queue("ir-compile", [(b.name, "") for b in unique.values()])
    tracked = functools.partial(tracked_call, "ir-compile", compile_program)
    with ThreadPoolExecutor(jobs) as pool:
        values = pool.map(tracked, unique.values())
        compiled = dict(zip(unique, values, strict=True))
    return {b.name: compiled[external_identity(b, profiles)] for b in benchmarks}


def benchmark_entries(listing: Path | None) -> list[dict[str, object]]:
    """Load configured entries without constructing unrelated suite programs."""
    with (listing or DEFAULT_SET).open("rb") as file:
        entries = tomllib.load(file).get("benchmark", [])
    for entry in entries:
        if not isinstance(entry.get("path"), str):
            fail(f"a [[benchmark]] in {listing or DEFAULT_SET} has no path")
    return entries


def catalog_benchmark(suite: Path, path: str, entry: dict[str, object]) -> Benchmark:
    """Resolve a catalog entry, retaining exclusions in unconfigured groups.

    Bitcode and MicroBenchmarks records document coverage without pretending
    their directories are SingleSource inputs. Their skipped reason is also
    the setup diagnostic for an explicit opt-in; no compiler consumes them.
    """
    if path.startswith(("Bitcode/", "MicroBenchmarks/")):
        unknown = set(entry) - {"path", "target", "skipped", "untimed", "code_size"}
        if unknown:
            fail(f"{path}: unsupported exclusion keys {', '.join(sorted(unknown))}")
        reason = entry.get("skipped")
        if not isinstance(reason, str) or not reason:
            fail(f"{path}: unconfigured suite group requires a skipped reason")
        target = entry.get("target", Path(path).name)
        if not isinstance(target, str):
            fail(f"{path}: target is a string")
        size = entry.get("code_size", "medium")
        if size not in CODE_SIZES:
            fail(f"{path}: invalid code_size")
        return Benchmark(
            name=path if target == Path(path).name else f"{path}/{target}",
            source=suite / path,
            skipped=reason,
            unavailable=reason,
            untimed=untimed_reason(path, entry) or reason,
            code_size=str(size),
        )
    if path.startswith("MultiSource/"):
        return multisource_benchmark(suite, path, entry)
    return suite_benchmark(suite, path, entry)


def default_set(
    suite: Path,
    listing: Path | None = None,
    code_sizes: tuple[str, ...] = CODE_SIZES,
) -> list[Benchmark]:
    """The entries of `listing` of the given code sizes: a MultiSource one is
    "medium" unless it says otherwise, anything else "small"."""
    result = []
    for entry in benchmark_entries(listing):
        path = entry.get("path")
        if not isinstance(path, str):
            fail(f"a [[benchmark]] in {listing or DEFAULT_SET} has no path")
        multisource = path.startswith(("MultiSource/", "Bitcode/", "MicroBenchmarks/"))
        size = entry.get("code_size", "medium" if multisource else "small")
        if size not in code_sizes:
            continue
        result.append(catalog_benchmark(suite, path, entry))
    return result


@functools.cache
def numbers_text(count: int) -> str:
    """`count` lines of small integers, some negative, the same every time."""
    return "".join(f"{i * 7 % 1000 - 300}\n" for i in range(count))


def select(
    specs: list[str],
    suite: Path,
    listing: Path | None = None,
    code_sizes: tuple[str, ...] = ("small",),
    include_skipped: bool = False,
) -> list[Benchmark]:
    if not specs:
        return [
            b
            for b in default_set(suite, listing, code_sizes)
            if include_skipped or b.skipped is None
        ]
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
        # The name a report shows, the path in llvm-test-suite, selects too.
        spec = spec.removeprefix("SingleSource/Benchmarks/")
        # A source path is also an alias for its configured entries. Resolve
        # those before the raw-source shortcut so flags and run settings survive.
        configured = [
            entry
            for entry in benchmark_entries(listing)
            if entry["path"] == spec.rstrip("/")
        ]
        if configured:
            for entry in configured:
                relative = str(entry["path"])
                benchmark = catalog_benchmark(suite, relative, entry)
                if benchmark not in result:
                    result.append(benchmark)
            continue
        if spec.startswith("MultiSource/") and (suite / spec).is_dir():
            result.append(multisource_benchmark(suite, spec.rstrip("/"), {}))
            continue
        suite_path = suite / "SingleSource" / "Benchmarks" / spec
        if suite_path.is_file():
            result.append(suite_benchmark(suite, spec))
            continue
        if known is None:
            known = default_set(suite, listing, CODE_SIZES)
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


@functools.cache
def benchmarking_inventory(suite: Path, build: Path) -> tuple[set[Path], set[Path]]:
    """Let upstream CMake decide suitability, including conditional targets.

    The ordinary build remains available for explicit opt-ins. This sibling
    configuration is only an inventory; no benchmark executable is built.
    Both paths inherit the suite/compiler identity in SUITE_BUILD's key.
    """
    # The lock of SUITE_BUILD, which eviction takes for both builds.
    with file_lock(build.with_name(build.name.removesuffix(".benchmarking") + ".lock")):
        _configure_suite(suite, build, benchmarking_only=True)
        bench_cache.touch(build)
    commands = json.loads((build / "compile_commands.json").read_text())
    sources = {
        (build / entry["directory"] / entry["file"]).resolve() for entry in commands
    }
    tests = {test.relative_to(build) for test in build.rglob("*.test")}
    return sources, tests


def suitable_benchmarks(
    benchmarks: list[Benchmark],
    suite: Path,
    *,
    include_unsuitable: bool,
    explicit: bool,
) -> list[Benchmark]:
    """Filter LLVM workloads by upstream membership and TOML skip reasons.

    Local IR and external suites keep their own selection contracts. A short
    workload marked untimed can still be useful for instruction analysis;
    duration alone is not an additional automatic exclusion here.
    """
    if include_unsuitable:
        return benchmarks
    suite = suite.resolve()
    inventory = None
    kept = []
    excluded = []
    for benchmark in benchmarks:
        source = benchmark.source.resolve()
        if benchmark.unavailable is None and (
            benchmark.external_build is not None
            or benchmark.is_ll
            or not source.is_relative_to(suite)
            or source.relative_to(suite).parts[:1]
            not in (("SingleSource",), ("MultiSource",))
        ):
            kept.append(benchmark)
            continue
        reason = benchmark.skipped
        if reason is None:
            if inventory is None:
                inventory = benchmarking_inventory(
                    suite, SUITE_BUILD.with_name(SUITE_BUILD.name + ".benchmarking")
                )
            sources, tests = inventory
            if source.is_file():
                included = source in sources
            else:
                test = source.relative_to(suite) / (
                    benchmark.name.rsplit("/", 1)[-1] + ".test"
                )
                included = test in tests
            if not included:
                reason = "excluded by upstream TEST_SUITE_BENCHMARKING_ONLY"
        if reason:
            excluded.append(f"{benchmark.name}: {reason}")
        else:
            kept.append(benchmark)
    if excluded:
        details = "\n  ".join(excluded)
        if explicit:
            fail(
                f"unsuitable LLVM benchmark(s):\n  {details}\nuse --include-unsuitable"
            )
        info(f"Skipping unsuitable LLVM benchmarks:\n  {details}")
    if benchmarks and not kept:
        fail("no suitable benchmarks selected; use --include-unsuitable to opt in")
    return kept


def parse_config(spec: str) -> Config:
    # Options may contain `=` themselves: a label ends before the first `@`.
    head, *args = spec.split("@")
    label, _, kind = head.partition("=")
    if not kind:
        label, kind = head.split(":", 1)[0], head
    name, _, path = kind.partition(":")
    if name == "clang":
        fail(
            "clang is no longer a configuration: it optimized the IR a second "
            "time; use llpc, llpc:PATH, llc or gcc"
        )
    if name not in ("llpc", "llc", "gcc"):
        fail(f"unknown configuration '{name}'; use llpc, llpc:PATH, llc or gcc")
    if path and name != "llpc":
        fail("only llpc takes a checkout path")
    if args and name == "llc":
        fail("only llpc and gcc take @ARG options")
    root = Path(path).expanduser().resolve() if path else ROOT
    if not (root / "cg_test.py").exists():
        fail(f"{root} has no cg_test.py")
    return Config(label=label, kind=name, root=root, args=tuple(args))


# ------------------------------------------------------------------ building


def run(
    command: list[str],
    cwd: Path | None = None,
    timeout: float | None = None,
    env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            command,
            capture_output=True,
            text=True,
            # A tool's diagnostics can quote binary program output, as
            # fpcmp's do for ALAC.
            errors="replace",
            cwd=cwd,
            env=CLANG_ENV if env is None else env,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as error:
        raise RuntimeError(f"timeout after {timeout:.0f}s: {command[0]}") from error


def compiler(benchmark: Benchmark) -> str:
    return "clang++" if benchmark.is_cxx else "clang"


def _unit_ir(unit: Unit, ll: Path, march: str) -> Path:
    """Compile `unit` to `ll`, a fresh file of the store."""
    if unit.source.suffix == ".ll":
        ll.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(unit.source, ll)
        return ll
    command = [
        "clang++" if unit.is_cxx else "clang",
        *SUITE_FLAGS,
        *march_flags(march),
        *unit.flags,
        "-S",
        "-emit-llvm",
        "-o",
        str(ll),
        str(unit.source),
    ]
    ll.parent.mkdir(parents=True, exist_ok=True)
    result = run(command)
    if result.returncode:
        raise RuntimeError(f"clang: {result.stderr.strip()[-300:]}")
    return ll


# What --lto runs instead of compiling each unit on its own: every unit to
# bitcode with clang's -flto/-flto=thin, then llvm-lto2 as the linker would
# run it, stopped before code generation (doc/bench_lto.md).
LTO_MODES = ("off", "thin", "full")
LTO_OPTIONS = ("-O3", "-relocation-model=pic", "-thinlto-threads=1")
# Symbols a program's own definition must stay visible for besides `main`:
# the C library and libstdc++ call these replacements by name.
LTO_EXPORTED = frozenset(
    (
        "main",
        "malloc",
        "free",
        "calloc",
        "realloc",
        "_Znwm",
        "_Znam",
        "_ZdlPv",
        "_ZdaPv",
        "_ZdlPvm",
        "_ZdaPvm",
    )
)
_SYMBOL_FLAGS = frozenset("DHPUWCIOTX-")


def lto_resolutions(bitcode: list[str], cwd: Path) -> list[str]:
    """llvm-lto2 `-r` options for linking `bitcode` into an executable: the
    first definition of a symbol prevails and is final in the link; only
    LTO_EXPORTED symbols stay visible to the objects outside, so that the
    rest may be internalized; undefined ones resolve elsewhere."""
    options: list[str] = []
    defined: set[str] = set()
    for path in bitcode:
        result = run(["llvm-lto2", "dump-symtab", path], cwd=cwd)
        if result.returncode:
            raise RuntimeError(f"llvm-lto2 dump-symtab: {result.stderr[-300:]}")
        for line in result.stdout.splitlines():
            flags, _, name = line.partition(" ")
            if len(flags) != 8 or not set(flags) <= _SYMBOL_FLAGS or not name:
                continue
            name = name.strip()
            resolution = ""
            if "U" not in flags:
                if name not in defined:
                    resolution = "pl"
                    defined.add(name)
                if name in LTO_EXPORTED:
                    resolution += "x"
            options.append(f"-r={path},{name},{resolution}")
    return options


def _lto_ir(
    benchmark: Benchmark,
    mode: str,
    march: str,
    outputs: list[Path],
    profile: Path | None = None,
) -> list[str]:
    """Compile `benchmark`'s units for `mode` LTO and write the optimized
    modules, before code generation, as IR to `outputs`: one per unit for
    ThinLTO, in unit order, one for full LTO. Everything runs in a temporary
    directory with names relative to it, so that no path of it reaches the
    IR (llvm-dis names the module after its input file). With `profile`, a
    .profdata file, the units are compiled with it (--pgo), and the result
    is clang's diagnostics of each unit."""
    diagnostics = []
    with tempfile.TemporaryDirectory(prefix="lto-") as name:
        work = Path(name)
        bitcode = []
        for index, unit in enumerate(benchmark.units):
            bc = work / f"{index}.bc"
            command = [
                "clang++" if unit.is_cxx else "clang",
                *(SUITE_FLAGS if profile is None else PGO_SUITE_FLAGS),
                *march_flags(march),
                *unit.flags,
                *([] if profile is None else [f"-fprofile-use={profile}"]),
                "-flto=thin" if mode == "thin" else "-flto",
                "-c",
                "-o",
                str(bc),
                str(unit.source),
            ]
            result = run(command)
            if result.returncode:
                raise RuntimeError(f"clang: {result.stderr.strip()[-300:]}")
            diagnostics.append(result.stderr)
            bitcode.append(bc.name)
        command = [
            "llvm-lto2",
            "run",
            *LTO_OPTIONS,
            "-save-temps",
            "-o",
            "out",
            *bitcode,
            *lto_resolutions(bitcode, work),
        ]
        result = run(command, cwd=work)
        if result.returncode:
            raise RuntimeError(f"llvm-lto2: {result.stderr.strip()[-300:]}")
        tasks = range(1, len(bitcode) + 1) if mode == "thin" else range(1)
        modules = [f"out.{task}.5.precodegen.bc" for task in tasks]
        if len(modules) != len(outputs):
            raise RuntimeError(f"{len(modules)} LTO modules for {len(outputs)}")
        for module, out in zip(modules, outputs, strict=True):
            out.parent.mkdir(parents=True, exist_ok=True)
            result = run(["llvm-dis", module, "-o", str(out)], cwd=work)
            if result.returncode:
                raise RuntimeError(f"llvm-dis: {result.stderr.strip()[-300:]}")
    return diagnostics


def lto_module_count(benchmark: Benchmark, mode: str) -> int:
    return len(benchmark.units) if mode == "thin" else 1


def _program_lto_ir(
    benchmark: Benchmark,
    store: ArtifactStore,
    base: dict[str, object],
    march: str,
    mode: str,
    profile: PgoProfile | None = None,
) -> list[Path] | str:
    """The post-LTO IR entries of a program, one per module. ThinLTO's
    imports and full LTO's merge depend on every unit, so one key covers
    the program; a module is published only after the whole run made it.
    With `profile`, the units are compiled with that profile (--pgo), which
    the key names by its contents."""
    key = {
        **base,
        "lto": mode,
        "lto_options": LTO_OPTIONS,
        "lto_exported": sorted(LTO_EXPORTED),
        "compiler": tool_version(compiler(benchmark)),
        "llvm-lto2": tool_version("llvm-lto2"),
        "units": [(str(unit.source), unit.flags) for unit in benchmark.units],
        "harness": code_identity(_lto_ir, lto_resolutions, _program_lto_ir),
        **({} if profile is None else pgo_ir_key(profile)),
    }
    keys = [
        {**key, "module": index} for index in range(lto_module_count(benchmark, mode))
    ]
    try:
        if not all(store.path("ll", k).exists() for k in keys):
            with tempfile.TemporaryDirectory(prefix="lto-ir-") as name:
                made = [Path(name) / f"{i}.ll" for i in range(len(keys))]
                diagnostics = _lto_ir(
                    benchmark,
                    mode,
                    march,
                    made,
                    None if profile is None else profile.path,
                )
                if profile is not None:
                    if mode == "full":
                        diagnostics = ["".join(diagnostics)]
                    for module, text in zip(made, diagnostics, strict=True):
                        pgo_annotate_ir(module, text)
                for k, module in zip(keys, made, strict=True):
                    with store.file("ll", k) as (path, reused):
                        if not reused:
                            shutil.copyfile(module, path)
        result = []
        for k in keys:
            with store.file("ll", k) as (_path, reused):
                if not reused:
                    raise RuntimeError("an LTO module entry vanished")
            result.append(store.path("ll", k))
        return result
    except RuntimeError as error:
        return str(error)


def ir_names(benchmark: Benchmark, lto: str = "off") -> list[str]:
    """How the IR files of `benchmark` are named in a run's directory: the
    first one names the program and its assembly and executable. Full LTO
    makes one module of the program, ThinLTO one per unit."""
    name = benchmark_directory(benchmark)
    if lto == "full" or not benchmark.multi_units:
        return [f"{name}.ll"]
    return [
        f"{name}/{index}_{unit.source.stem}.ll"
        for index, unit in enumerate(benchmark.units)
    ]


def _program_ir(
    benchmark: Benchmark, store: ArtifactStore, base: dict[str, object], march: str
) -> list[Path] | str:
    """The IR entries of a program's translation units, one each, or why
    clang failed to produce them, which affects only that program."""
    try:
        result = []
        for unit in benchmark.units:
            key = {
                **base,
                "compiler": tool_version("clang++" if unit.is_cxx else "clang"),
                "source": str(unit.source),
                "unit_flags": unit.flags,
            }
            with store.file("ll", key) as (path, reused):
                if not reused:
                    _unit_ir(unit, path, march)
            result.append(store.path("ll", key))
        return result
    except RuntimeError as error:
        return str(error)


def suite_ir_base(suite: Path, commit: str, march: str) -> dict[str, object]:
    """What every IR key of the test suite's programs has: the suite, its
    commit, the flags and target, the compiler's environment."""
    return {
        "suite": str(suite),
        "commit": commit,
        "flags": SUITE_FLAGS,
        "march": march,
        "native_cpu": native_cpu(march),
        "environment_sha256": digest(tool_environment(CLANG_ENV)),
        "harness": code_identity(_unit_ir),
    }


def _source_program_ir(
    benchmark: Benchmark,
    store: ArtifactStore,
    base: dict[str, object],
    march: str,
    lto: str,
    profiles: dict[str, PgoProfile],
) -> list[Path] | str:
    """The IR of a test-suite program as `prepare_ir()` asks for it."""
    profile = profiles.get(benchmark.name)
    if lto != "off":
        return _program_lto_ir(benchmark, store, base, march, lto, profile)
    if profile is not None:
        return _pgo_program_ir(benchmark, store, base, march, profile)
    return _program_ir(benchmark, store, base, march)


def prepare_ir(
    benchmarks: list[Benchmark],
    suite: Path,
    build: Path,
    march: str,
    jobs: int = 1,
    links: Path | None = None,
    lto: str = "off",
    profiles: dict[str, PgoProfile] | None = None,
) -> dict[str, list[Path] | str]:
    """The IR of each translation unit of `benchmarks`, an entry of its own
    keyed by the suite commit, the unit's source and flags, the compiler and
    the target, so that any selection reuses the units compiled for another.
    With `lto` thin or full, the modules LTO optimizes them into instead,
    keyed by the program (`_program_lto_ir()`). A program with a profile in
    `profiles` (--pgo) is compiled with it (`_pgo_program_ir()`).

    A program clang fails to compile maps to its error message, and the
    others still get their IR. With `links`, the files are links there, named
    as `ir_names()` says, so that a run names its programs, not hashes."""
    external = [b for b in benchmarks if b.external_build is not None]
    benchmarks = [b for b in benchmarks if b.external_build is None]
    result: dict[str, list[Path] | str] = dict(
        prepare_external_ir(external, build, march, jobs, lto, profiles)
    )
    sources = [benchmark for benchmark in benchmarks if not benchmark.is_ll]
    result.update(
        {
            benchmark.name: [benchmark.source]
            for benchmark in benchmarks
            if benchmark.is_ll
        }
    )
    if sources:
        commit = git_version(suite)
        base = suite_ir_base(suite, commit, march)
        store = ArtifactStore(build)
        program = functools.partial(
            _source_program_ir,
            store=store,
            base=base,
            march=march,
            lto=lto,
            profiles=profiles or {},
        )
        TRACKER.queue("ir-compile", [(b.name, "") for b in sources])
        tracked = functools.partial(tracked_call, "ir-compile", program)
        with ThreadPoolExecutor(jobs) as pool:
            compiled = list(pool.map(tracked, sources))
        # Detect edits made during the build; the entries name the commit.
        if git_version(suite) != commit:
            fail(f"{suite}: commit changed while building IR")
        result.update(zip((b.name for b in sources), compiled, strict=True))
    if links is None:
        return result
    for benchmark in [*external, *sources]:
        paths = result[benchmark.name]
        if isinstance(paths, str):
            continue
        named = [links / name for name in ir_names(benchmark, lto)]
        for path, link in zip(paths, named, strict=True):
            if path.parent == build / "data" and not bench_cache.pin(path, link):
                raise RuntimeError(f"{benchmark.name}: IR entry {path.name} vanished")
            if path.parent != build / "data":
                symlink(path, link)  # A local .ll file, not an entry.
        result[benchmark.name] = named
    return result


# ------------------------------------------------------------------ --pgo

# Profile-guided IR (doc/bench_pgo.md): clang alone builds and runs an
# instrumented program on a training input, and both backends compile the
# IR clang annotates with the merged profile. IR-level instrumentation; the
# counters are updated atomically, so threads cannot lose counts.
PGO_INSTRUMENT = ("-fprofile-generate", "-fprofile-update=atomic")
# The profile-use compile drops -w, which would silence the warnings that
# tell a stale profile (hash mismatches) and functions it does not cover.
PGO_DIAGNOSTICS = (
    "-Wno-everything",
    "-Wbackend-plugin",
    "-mllvm",
    "-pgo-warn-missing-function",
)
PGO_SUITE_FLAGS = (*(flag for flag in SUITE_FLAGS if flag != "-w"), *PGO_DIAGNOSTICS)
PGO_TRAIN_CHOICES = ("auto", "small", "same")
PGO_TRAINED = {
    "small": "PGO profile from the SMALL_PROBLEM_SIZE input",
    "same": "PGO profile from the measured input (no other input)",
    "workload": "PGO profile from the training workloads",
    "path": "PGO profile given with --pgo path:",
}
_PGO_MISMATCH = "function control flow change detected"
_PGO_UNPROFILED = "no profile data available for function"
_PGO_NOTE = re.compile(
    r"; bench\.py --pgo: (\d+) hash mismatches, (\d+) functions without profile"
)
_PGO_SOURCE_SUFFIXES = frozenset(
    (".c", ".h", ".cc", ".cpp", ".cxx", ".C", ".hh", ".hpp", ".hxx", ".inc")
)


@dataclass(slots=True)
class PgoProfile:
    """The profile a program's IR is compiled with: the merged .profdata
    (pinned into the run), its SHA-256, which input trained it and what
    `llvm-profdata show` says about it."""

    path: Path
    sha256: str
    # small, same (the measured input), workload (an external training
    # workload) or path (given with --pgo path:FILE).
    train: str
    summary: dict[str, int] = field(default_factory=dict)
    # The training workloads' names, for train == "workload".
    workloads: tuple[str, ...] = ()

    @property
    def train_equals_measure(self) -> bool:
        return self.train == "same"


def parse_pgo(spec: str) -> tuple[str, Path | None]:
    """--pgo's value: off, train, or path:FILE of an existing profile."""
    if spec in ("off", "train"):
        return spec, None
    kind, _, where = spec.partition(":")
    if kind != "path" or not where:
        fail(f"--pgo is off, train or path:FILE.profdata, not {spec!r}")
    path = Path(where).expanduser().resolve()
    if not path.is_file():
        fail(f"--pgo {spec}: no such profile")
    return "path", path


def pgo_train_choice(relative: str, entry: dict[str, object]) -> str:
    """A catalog entry's `pgo_train`: auto (the default), small or same."""
    choice = entry.get("pgo_train", "auto")
    if choice not in PGO_TRAIN_CHOICES:
        fail(f"{relative}: pgo_train is one of {', '.join(PGO_TRAIN_CHOICES)}")
    return str(choice)


def pgo_use_counts(diagnostics: str) -> tuple[int, int]:
    """Hash mismatches and functions without profile data among clang's
    diagnostics of a profile-use compile."""
    return diagnostics.count(_PGO_MISMATCH), diagnostics.count(_PGO_UNPROFILED)


def pgo_annotate_ir(ll: Path, diagnostics: str) -> None:
    """Put what the profile-use compile said about the profile in front of
    `ll` as a comment, so that a cached entry still tells it."""
    mismatches, unprofiled = pgo_use_counts(diagnostics)
    text = ll.read_text(encoding="utf-8")
    ll.write_text(
        f"; bench.py --pgo: {mismatches} hash mismatches, {unprofiled} "
        f"functions without profile\n{text}",
        encoding="utf-8",
    )


def pgo_ir_counts(lls: list[Path]) -> tuple[int, int]:
    """The hash mismatches and unprofiled functions `pgo_annotate_ir()`
    recorded in a program's IR files."""
    mismatches = unprofiled = 0
    for ll in lls:
        with ll.open(encoding="utf-8") as file:
            match = _PGO_NOTE.match(file.readline())
        if match:
            mismatches += int(match[1])
            unprofiled += int(match[2])
    return mismatches, unprofiled


def pgo_ir_key(profile: PgoProfile) -> dict[str, object]:
    """What a profile adds to an IR key: its contents and the flags it is
    used with, not where it is."""
    return {"pgo": profile.sha256, "pgo_flags": PGO_SUITE_FLAGS}


def _pgo_unit_ir(unit: Unit, ll: Path, march: str, profile: Path) -> None:
    """Compile `unit` to `ll` with `profile` and note clang's view of the
    profile in it."""
    command = [
        "clang++" if unit.is_cxx else "clang",
        *PGO_SUITE_FLAGS,
        *march_flags(march),
        *unit.flags,
        f"-fprofile-use={profile}",
        "-S",
        "-emit-llvm",
        "-o",
        str(ll),
        str(unit.source),
    ]
    ll.parent.mkdir(parents=True, exist_ok=True)
    result = run(command)
    if result.returncode:
        raise RuntimeError(f"clang: {result.stderr.strip()[-300:]}")
    pgo_annotate_ir(ll, result.stderr)


def _pgo_program_ir(
    benchmark: Benchmark,
    store: ArtifactStore,
    base: dict[str, object],
    march: str,
    profile: PgoProfile,
) -> list[Path] | str:
    """The profile-annotated IR entries of a program's units, keyed as the
    plain ones are and by the profile's contents."""
    try:
        result = []
        for unit in benchmark.units:
            key = {
                **base,
                "harness": code_identity(_pgo_unit_ir),
                "compiler": tool_version("clang++" if unit.is_cxx else "clang"),
                "source": str(unit.source),
                "unit_flags": unit.flags,
                **pgo_ir_key(profile),
            }
            with store.file("ll", key) as (path, reused):
                if not reused:
                    _pgo_unit_ir(unit, path, march, profile.path)
            result.append(store.path("ll", key))
        return result
    except RuntimeError as error:
        return str(error)


def pgo_sources_test_small(benchmark: Benchmark) -> bool:
    """Whether a source next to the program's units tests SMALL_PROBLEM_SIZE,
    so that the small configuration compiles another program."""
    directories = {unit.source.parent for unit in benchmark.units}
    for directory in directories:
        for path in directory.iterdir():
            if (
                path.suffix in _PGO_SOURCE_SUFFIXES
                and path.is_file()
                and b"SMALL_PROBLEM_SIZE" in path.read_bytes()
            ):
                return True
    return False


# What the SMALL_PROBLEM_SIZE configuration adds to every unit; whether a
# source reads it is pgo_sources_test_small()'s question.
_PGO_SMALL_DEFINE = "-DSMALL_PROBLEM_SIZE"


def _unit_without_small_define(unit: Unit, build: Path) -> tuple[str, tuple[str, ...]]:
    """`unit` as the configurations can share it: without the small define,
    and with the paths into the configured `build` relative to it."""
    flags: list[str] = []
    words = iter(unit.flags)
    for word in words:
        if word == "-D":
            value = next(words, "")
            if value != _PGO_SMALL_DEFINE[2:]:
                flags += [word, value]
        elif word != _PGO_SMALL_DEFINE:
            flags.append(word.replace(str(build), "<build>"))
    return str(unit.source).replace(str(build), "<build>"), tuple(flags)


def pgo_small_units_differ(
    normal: tuple[Unit, ...], build: Path, small: tuple[Unit, ...], small_build: Path
) -> bool:
    """Whether the SMALL_PROBLEM_SIZE configuration `small_build` compiles
    other units than `build`, or the same with other flags than its own
    define, such as Polybench's `-DSMALL_DATASET` or Obsequi's smaller hash
    table: the small reference output then belongs to another program."""
    return sorted(_unit_without_small_define(unit, small_build) for unit in small) != (
        sorted(_unit_without_small_define(unit, build) for unit in normal)
    )


def pgo_small_test(benchmark: Benchmark, build: Path, small: Path) -> Path | None:
    """The lit test of `benchmark` in the SMALL_PROBLEM_SIZE configuration
    `small` of the suite `build`, if it runs the program another way there:
    other arguments, input or reference."""
    if benchmark.lit_test is None or not benchmark.lit_test.is_relative_to(build):
        return None
    test = small / benchmark.lit_test.relative_to(build)
    if not test.is_file():
        return None
    if test.read_text("utf-8") == benchmark.lit_test.read_text("utf-8"):
        return None
    return test


def pgo_small_build(suite: Path, state: Path) -> Path:
    """The test suite configured with SMALL_PROBLEM_SIZE, a directory entry
    beside the normal one, under its own lock."""
    build = ArtifactStore(state).path(
        "suite_build", [SUITE_BUILD.name, "SMALL_PROBLEM_SIZE=ON"]
    )
    with file_lock(build.with_name(build.name + ".lock")):
        _configure_suite(suite, build, small=True)
        bench_cache.touch(build)
    return build


def pgo_training(
    benchmark: Benchmark, choice: str, suite: Path, state: Path, runtime: Path
) -> tuple[Benchmark, str, str | None]:
    """The program as it trains: its small input where the suite has one
    that does not change its code, neither through the sources nor through
    the flags the configuration gives them, else its measured input, in a
    private runtime copy under `runtime`; which of the two, and the
    reference output to check the training run against."""
    if choice not in PGO_TRAIN_CHOICES:
        raise RuntimeError(f"no training input {choice!r}")
    if choice in ("auto", "small"):
        test = None
        if benchmark.lit_test is not None and not pgo_sources_test_small(benchmark):
            small = pgo_small_build(suite, state)
            test = pgo_small_test(benchmark, SUITE_BUILD, small)
        train = None
        if test is not None:
            train = configured_benchmark(
                small,
                benchmark.source,
                str(test.parent.relative_to(small)),
                {"target": test.stem},
            )
            if pgo_small_units_differ(benchmark.units, SUITE_BUILD, train.units, small):
                train = None
        if train is not None:
            train.name = benchmark.name
            train.environment = benchmark.environment
            # Train what is measured: the normal configuration's units.
            train.multi_units = benchmark.multi_units
            train.libraries = benchmark.libraries
            expected = prepare_benchmark(train, runtime, state)
            return train, "small", expected
    if choice == "small":
        raise RuntimeError("no small input that leaves the program's code alone")
    train = dataclasses.replace(benchmark)
    expected = prepare_benchmark(train, runtime, state)
    return train, "same", expected


def pgo_external_training(
    benchmark: Benchmark, choice: str, state: Path, runtime: Path
) -> tuple[list[tuple[Benchmark, str | None]], str]:
    """`pgo_training()` for an external workload: `auto` trains on the
    training workloads its `pgo_train` names, which have to run the same
    executable, each in a private runtime copy below `runtime`, and on the
    measured input where it names none. The runs with their reference
    checks, and which of the two."""
    if choice == "small":
        raise RuntimeError(
            "an external suite has no SMALL_PROBLEM_SIZE input; "
            "its pgo_train names training workloads"
        )
    build = benchmark.external_build
    if choice == "auto" and benchmark.pgo_train_tests and build is not None:
        prefix = benchmark.name.split("/", 1)[0]
        runs = []
        for index, test in enumerate(benchmark.pgo_train_tests):
            train = external_benchmark(build, prefix, test, {})
            if train.units != benchmark.units:
                raise RuntimeError(
                    f"training workload {train.name} runs another program"
                )
            expected = prepare_benchmark(train, runtime / str(index), state)
            runs.append((train, expected))
        return runs, "workload"
    train = dataclasses.replace(benchmark)
    expected = prepare_benchmark(train, runtime, state)
    return [(train, expected)], "same"


def pgo_run_fields(train: Benchmark) -> dict[str, object]:
    """A training run as a runtime key names it, without the executable:
    the arguments and environment of an external workload name the
    directory its private runtime copy was made from, not the copy, whose
    path holds the random name of the run (`origin_paths()`)."""
    args, environment = origin_paths(train)
    return {
        "args": args,
        "stdin": file_hash(train.stdin)
        if train.stdin and not train.numbers
        else hashlib.sha256(
            _input_text(train).encode("utf-8", errors="surrogateescape")
        ).hexdigest(),
        "directory": Path(train.runtime_origin or train.run_directory).name,
        "files": train.runtime_files,
        "environment_sha256": digest(environment),
    }


def origin_paths(benchmark: Benchmark) -> tuple[tuple[str, ...], dict[str, str]]:
    """The arguments and execution environment of `benchmark`, with the
    paths into the private runtime copy of an external workload mapped back
    to the directory it copies (`runtime_origin`), as `runtime_key()` maps
    them. Copying mapped every path below that directory into the copy
    (`remap_external_runtime()`), and mapping it back undoes that; the
    copy's own spelling and its resolved one both count. Anything else,
    and every program without a private copy, stays as it is."""
    environment = execution_environment(benchmark)
    origin = benchmark.runtime_origin
    if benchmark.external_build is None or not origin:
        return benchmark.args, environment
    directory = benchmark.run_directory
    replacements = {str(directory): origin, str(directory.resolve()): origin}
    environment.update(
        (key, remap_external_word(value, replacements))
        for key, value in benchmark.environment
    )
    args = tuple(remap_external_word(w, replacements) for w in benchmark.args)
    return args, environment


def pgo_trainer(benchmark: Benchmark, lto: str) -> Callable[..., None]:
    """What trains `benchmark`'s profile: `_pgo_train()` for a test-suite
    program without LTO, whose profiles keep their keys from before the
    other builds existed, `_pgo_train_runs()` for every other."""
    if lto == "off" and benchmark.external_build is None:
        return _pgo_train
    return functools.partial(_pgo_train_runs, mode=lto)


def pgo_profile_key(
    benchmark: Benchmark,
    train: Benchmark | list[Benchmark],
    kind: str,
    base: dict[str, object],
    lto: str = "off",
) -> dict[str, object]:
    """What decides a training profile: the IR key's fields for every unit,
    the instrumentation, the libraries, the training runs as a runtime key
    names them (without the executable, which is made only on a miss), the
    profile tools and the harness of `pgo_trainer()`. A profile trained with
    --lto thin or full adds the LTO mode and what `_program_lto_ir()` keys
    LTO by. A test-suite program's profile trained without LTO has the key
    it had before other builds trained."""
    trains = [train] if isinstance(train, Benchmark) else train
    runs = (
        pgo_run_fields(trains[0])
        if len(trains) == 1
        else {"runs": [pgo_run_fields(t) for t in trains]}
    )
    trainer = pgo_trainer(benchmark, lto)
    harness = code_identity(_pgo_train if trainer is _pgo_train else _pgo_train_runs)
    lto_fields: dict[str, object] = {}
    if lto != "off":
        lto_fields = {
            "lto": lto,
            "lto_options": LTO_OPTIONS,
            "lto_exported": sorted(LTO_EXPORTED),
            "llvm-lto2": tool_version("llvm-lto2"),
        }
    return {
        **base,
        "harness": harness,
        "instrument": PGO_INSTRUMENT,
        "compilers": [tool_version(compiler(benchmark))]
        + [
            tool_version("clang++" if unit.is_cxx else "clang")
            for unit in benchmark.units
        ],
        "units": [(str(unit.source), unit.flags) for unit in benchmark.units],
        "libraries": benchmark.libraries,
        "train": kind,
        **runs,
        "setarch": "-R",
        "llvm-profdata": tool_version("llvm-profdata"),
        **lto_fields,
    }


def _pgo_train(
    benchmark: Benchmark,
    train: Benchmark,
    expected: str | None,
    work: Path,
    march: str,
    out: Path,
) -> None:
    """Build `benchmark` instrumented with clang alone, run it on `train`'s
    input without address randomization, check its output, and merge the
    raw profiles it writes into `out`."""
    if work.exists():
        shutil.rmtree(work)
    raw = work / "raw"
    raw.mkdir(parents=True)
    objects = []
    for index, unit in enumerate(benchmark.units):
        obj = work / f"unit-{index}.o"
        command = [
            "clang++" if unit.is_cxx else "clang",
            *SUITE_FLAGS,
            *march_flags(march),
            *unit.flags,
            *PGO_INSTRUMENT,
            "-c",
            "-o",
            str(obj),
            str(unit.source),
        ]
        result = run(command, timeout=COMPILE_TIMEOUT)
        if result.returncode:
            raise RuntimeError(f"instrumented clang: {result.stderr.strip()[-300:]}")
        objects.append(str(obj))
    exe = work / "instrumented"
    result = run(
        [
            compiler(benchmark),
            PGO_INSTRUMENT[0],
            "-o",
            str(exe),
            *objects,
            *benchmark.libraries,
            "-lm",
        ]
    )
    if result.returncode:
        raise RuntimeError(f"instrumented link: {result.stderr.strip()[-200:]}")
    setarch = host_tool("setarch")
    if setarch is None:
        raise RuntimeError("setarch (util-linux) is needed for PGO training")
    # One raw profile per process (%p) and module signature (%m).
    running = dataclasses.replace(
        train,
        environment=(
            *train.environment,
            ("LLVM_PROFILE_FILE", str(raw / "%m-%p.profraw")),
        ),
    )
    output = execute(running, exe, prefix=(setarch, "-R"))
    wrong = check_output(running, output, expected)
    if wrong is not None:
        raise RuntimeError(f"training run: {wrong}")
    profiles = sorted(str(path) for path in raw.glob("*.profraw"))
    if not profiles:
        raise RuntimeError("the training run wrote no profile")
    result = run(
        ["llvm-profdata", "merge", "--num-threads=1", "-o", str(out), *profiles]
    )
    if result.returncode:
        raise RuntimeError(f"llvm-profdata merge: {result.stderr.strip()[-200:]}")


# Definitions of instrumented bitcode that the profile runtime refers to,
# which the LTO link of a training build keeps visible, as a linker does
# for a symbol a native object references. __llvm_profile_raw_version
# carries the IR-level flag the raw profile's header needs.
PGO_RUNTIME_PREFIX = "__llvm_profile_"


def pgo_lto_resolutions(bitcode: list[str], cwd: Path) -> list[str]:
    """`lto_resolutions()` for an instrumented build: the program's own
    definitions the profile runtime reads stay visible too."""
    options = []
    for option in lto_resolutions(bitcode, cwd):
        head, _, resolution = option.rpartition(",")
        name = head.partition(",")[2]
        if name.startswith(PGO_RUNTIME_PREFIX) and "p" in resolution:
            resolution = resolution.replace("x", "") + "x"
        options.append(f"{head},{resolution}")
    return options


def _pgo_lto_instrumented(
    benchmark: Benchmark, mode: str, march: str, work: Path
) -> Path:
    """Build `benchmark` instrumented as --lto `mode` compiles it, in
    `work`: every unit with `_lto_ir()`'s pre-link command, the profile
    flags in place of -fprofile-use, then llvm-lto2 with its options and
    resolutions through code generation, and the objects it writes linked
    as the training build without LTO links its own. Returns the program."""
    bitcode = []
    for index, unit in enumerate(benchmark.units):
        bc = work / f"{index}.bc"
        command = [
            "clang++" if unit.is_cxx else "clang",
            *SUITE_FLAGS,
            *march_flags(march),
            *unit.flags,
            *PGO_INSTRUMENT,
            "-flto=thin" if mode == "thin" else "-flto",
            "-c",
            "-o",
            str(bc),
            str(unit.source),
        ]
        result = run(command, timeout=COMPILE_TIMEOUT)
        if result.returncode:
            raise RuntimeError(f"instrumented clang: {result.stderr.strip()[-300:]}")
        bitcode.append(bc.name)
    command = [
        "llvm-lto2",
        "run",
        *LTO_OPTIONS,
        "-o",
        "out",
        *bitcode,
        *pgo_lto_resolutions(bitcode, work),
    ]
    result = run(command, cwd=work)
    if result.returncode:
        raise RuntimeError(f"instrumented llvm-lto2: {result.stderr.strip()[-300:]}")
    # out.0 is the full LTO module, out.1 to out.N the ThinLTO ones.
    objects = sorted(
        (path for path in work.glob("out.*") if path.suffix[1:].isdigit()),
        key=lambda path: int(path.suffix[1:]),
    )
    if not objects:
        raise RuntimeError("instrumented llvm-lto2 wrote no object")
    exe = work / "instrumented"
    result = run(
        [
            compiler(benchmark),
            PGO_INSTRUMENT[0],
            "-o",
            str(exe),
            *(str(path) for path in objects),
            *benchmark.libraries,
            "-lm",
        ]
    )
    if result.returncode:
        raise RuntimeError(f"instrumented link: {result.stderr.strip()[-200:]}")
    return exe


def _pgo_instrumented(benchmark: Benchmark, mode: str, march: str, work: Path) -> Path:
    """Build `benchmark` instrumented in `work` as --lto `mode` compiles
    it, and return the program. Without LTO, every unit with the flags of
    its IR and `PGO_INSTRUMENT`, linked with the program's libraries, as
    `_pgo_train()` builds it; with LTO, `_pgo_lto_instrumented()`."""
    if mode != "off":
        return _pgo_lto_instrumented(benchmark, mode, march, work)
    objects = []
    for index, unit in enumerate(benchmark.units):
        obj = work / f"unit-{index}.o"
        command = [
            "clang++" if unit.is_cxx else "clang",
            *SUITE_FLAGS,
            *march_flags(march),
            *unit.flags,
            *PGO_INSTRUMENT,
            "-c",
            "-o",
            str(obj),
            str(unit.source),
        ]
        result = run(command, timeout=COMPILE_TIMEOUT)
        if result.returncode:
            raise RuntimeError(f"instrumented clang: {result.stderr.strip()[-300:]}")
        objects.append(str(obj))
    exe = work / "instrumented"
    result = run(
        [
            compiler(benchmark),
            PGO_INSTRUMENT[0],
            "-o",
            str(exe),
            *objects,
            *benchmark.libraries,
            "-lm",
        ]
    )
    if result.returncode:
        raise RuntimeError(f"instrumented link: {result.stderr.strip()[-200:]}")
    return exe


def _pgo_train_runs(
    benchmark: Benchmark,
    runs: list[tuple[Benchmark, str | None]],
    work: Path,
    march: str,
    out: Path,
    *,
    mode: str,
) -> None:
    """Build `benchmark` instrumented for --lto `mode` once
    (`_pgo_instrumented()`), run it on each training run's input as
    `_pgo_train()` runs its one, check each output, and merge all their raw
    profiles into `out`."""
    if work.exists():
        shutil.rmtree(work)
    raw = work / "raw"
    raw.mkdir(parents=True)
    exe = _pgo_instrumented(benchmark, mode, march, work)
    setarch = host_tool("setarch")
    if setarch is None:
        raise RuntimeError("setarch (util-linux) is needed for PGO training")
    for train, expected in runs:
        # One raw profile per process (%p) and module signature (%m).
        running = dataclasses.replace(
            train,
            environment=(
                *train.environment,
                ("LLVM_PROFILE_FILE", str(raw / "%m-%p.profraw")),
            ),
        )
        output = execute(running, exe, prefix=(setarch, "-R"))
        wrong = check_output(running, output, expected)
        if wrong is not None:
            raise RuntimeError(f"training run {train.name}: {wrong}")
    profiles = sorted(str(path) for path in raw.glob("*.profraw"))
    if not profiles:
        raise RuntimeError("the training run wrote no profile")
    result = run(
        ["llvm-profdata", "merge", "--num-threads=1", "-o", str(out), *profiles]
    )
    if result.returncode:
        raise RuntimeError(f"llvm-profdata merge: {result.stderr.strip()[-200:]}")


def pgo_profile_summary(profile: Path) -> dict[str, int]:
    """`llvm-profdata show`'s totals: functions, the largest function count
    and the sum of all counts."""
    result = run(["llvm-profdata", "show", str(profile)])
    if result.returncode:
        raise RuntimeError(f"llvm-profdata show: {result.stderr.strip()[-200:]}")
    names = {
        "Total functions": "functions",
        "Maximum function count": "max_function_count",
        "Total count": "total_count",
    }
    summary = {}
    for line in result.stdout.splitlines():
        label, _, value = line.partition(":")
        if label.strip() in names and value.strip().isdigit():
            summary[names[label.strip()]] = int(value)
    return summary


def pgo_runs(
    benchmark: Benchmark, choice: str, suite: Path, state: Path, runtime: Path
) -> tuple[list[tuple[Benchmark, str | None]], str]:
    """The training runs of `benchmark` with their reference checks, in
    private runtime copies below `runtime`, and what they train on
    (`pgo_training()`, `pgo_external_training()`)."""
    if benchmark.external_build is None:
        train, kind, expected = pgo_training(benchmark, choice, suite, state, runtime)
        return [(train, expected)], kind
    if refusal := whole_program_refusal(benchmark, "--pgo"):
        raise RuntimeError(refusal)
    return pgo_external_training(benchmark, choice, state, runtime)


def pgo_profile(
    benchmark: Benchmark,
    *,
    choice: str | None,
    suite: Path,
    state: Path,
    work: Path,
    march: str,
    check_determinism: bool = False,
    lto: str = "off",
) -> PgoProfile | str:
    """The training profile of `benchmark`, an entry of the state made on a
    miss and pinned into the run's `work` directory, or why training failed,
    which affects only this program. `choice` overrides the program's own
    `pgo_train`. `check_determinism` trains twice and requires the same
    profile, the second time in fresh runtime copies at the same paths: a
    training run may change its files, as 456.hmmer leaves the HMM file it
    writes behind, and the next run would take another path through the
    program. The training build is the one --lto `lto` uses the profile in
    (`pgo_trainer()`)."""
    directory = work / benchmark_directory(benchmark)
    runtime = directory / "runtime"
    choice = choice or benchmark.pgo_train
    try:
        runs, kind = pgo_runs(benchmark, choice, suite, state, runtime)
        if benchmark.external_build is None:
            base = suite_ir_base(suite, git_version(suite), march)
        else:
            base = external_ir_base(benchmark, march)
        key = pgo_profile_key(benchmark, [train for train, _ in runs], kind, base, lto)
        trainer = pgo_trainer(benchmark, lto)
        store = ArtifactStore(state)
        pinned = directory / "train.profdata"
        with store.file("profdata", key, pin=pinned, refresh=check_determinism) as (
            path,
            reused,
        ):
            if not reused:
                outputs = [path]
                if check_determinism:
                    outputs.append(directory / "again.profdata")
                for index, out in enumerate(outputs):
                    if index:
                        shutil.rmtree(runtime)
                        runs, _ = pgo_runs(benchmark, choice, suite, state, runtime)
                    if trainer is _pgo_train:
                        ((train, expected),) = runs
                        _pgo_train(
                            benchmark, train, expected, directory / "build", march, out
                        )
                    else:
                        trainer(benchmark, runs, directory / "build", march, out)
                if check_determinism and file_hash(outputs[1]) != file_hash(path):
                    raise RuntimeError("two training runs gave different profiles")
        return PgoProfile(
            pinned,
            file_hash(pinned),
            kind,
            pgo_profile_summary(pinned),
            tuple(train.name for train, _ in runs) if kind == "workload" else (),
        )
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        return f"PGO training: {error}"[:300]


def pgo_refusal(benchmarks: list[Benchmark], configs: list[Config]) -> str | None:
    """Why --pgo cannot run these, or None: gcc has profiles of its own, and
    a local .ll file has no sources to build the training program from."""
    if any(config.kind == "gcc" for config in configs):
        return "--pgo does not apply to -c gcc, which has profiles of its own"
    unsupported = [b.name for b in benchmarks if b.is_ll]
    if unsupported:
        return f"--pgo needs programs built from sources: {', '.join(unsupported)}"
    return None


def prepare_pgo_profiles(
    benchmarks: list[Benchmark],
    *,
    mode: str,
    path: Path | None,
    choice: str | None,
    suite: Path,
    state: Path,
    work: Path,
    march: str,
    jobs: int,
    check_determinism: bool,
    lto: str = "off",
) -> dict[str, PgoProfile | str]:
    """The profile of each program for --pgo `mode`: the given file for
    path, otherwise trained per program (`pgo_profile()`), with the
    training input `choice` or each program's own `pgo_train`, built for
    --lto `lto` as the profile-use build is."""
    if mode == "path":
        assert path is not None
        pinned = work / path.name
        work.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, pinned)
        profile = PgoProfile(
            pinned, file_hash(pinned), "path", pgo_profile_summary(pinned)
        )
        return {benchmark.name: profile for benchmark in benchmarks}
    train = functools.partial(
        pgo_profile,
        choice=choice,
        suite=suite,
        state=state,
        work=work,
        march=march,
        check_determinism=check_determinism,
        lto=lto,
    )
    identities = [pgo_training_identity(b, choice) for b in benchmarks]
    unique = dict(zip(identities, benchmarks, strict=True))
    TRACKER.queue("pgo-train", [(b.name, "") for b in unique.values()])
    tracked = functools.partial(tracked_call, "pgo-train", train)
    with ThreadPoolExecutor(jobs) as pool:
        made = dict(zip(unique, pool.map(tracked, unique.values()), strict=True))
    return {
        b.name: made[identity]
        for b, identity in zip(benchmarks, identities, strict=True)
    }


def pgo_training_identity(benchmark: Benchmark, choice: str | None) -> object:
    """Which workloads train once for all: those of one external executable
    that name the same training workload. Any other trains on its own."""
    if (
        benchmark.external_build is not None
        and benchmark.pgo_train_tests
        and (choice or benchmark.pgo_train) == "auto"
    ):
        return (benchmark.external_build, benchmark.units, benchmark.pgo_train_tests)
    return benchmark.name


def pgo_json(
    mode: str, profiles: dict[str, PgoProfile], irs: dict[str, list[Path] | str]
) -> dict[str, Any]:
    """The run's --pgo record: the mode, the flags, and per program the
    training input, whether it is the measured one, the profile's hash and
    totals, and what the profile-use compile said about it."""
    programs: dict[str, object] = {}
    for name, profile in profiles.items():
        lls = irs.get(name)
        mismatches, unprofiled = pgo_ir_counts(lls) if isinstance(lls, list) else (0, 0)
        programs[name] = {
            "train": profile.train,
            **(
                {"train_workloads": list(profile.workloads)}
                if profile.workloads
                else {}
            ),
            # A measured workload among its own training workloads, as
            # SPEC's train inputs are, counts as trained on its input.
            "train_equals_measure": profile.train_equals_measure
            or name in profile.workloads,
            "profdata_sha256": profile.sha256,
            **profile.summary,
            "hash_mismatches": mismatches,
            "unprofiled_functions": unprofiled,
        }
    return {
        "mode": mode,
        "instrumentation": "ir",
        "instrument_flags": PGO_INSTRUMENT,
        "use_flags": PGO_SUITE_FLAGS,
        "programs": programs,
    }


def pgo_notes(record: dict[str, Any] | None) -> list[str]:
    """The lines reports print about --pgo: what the IR was trained with,
    which programs trained on their measured input, and stale profiles."""
    if not record:
        return []
    programs: dict[str, dict[str, Any]] = record.get("programs", {})
    lines = [
        f"PGO ({record.get('mode')}): both backends compile IR clang "
        "annotated with a profile from an instrumented clang build"
    ]
    same = sorted(n for n, p in programs.items() if p.get("train_equals_measure"))
    if same:
        lines.append(
            "PGO trained on the measured input (no separate training input): "
            + ", ".join(same)
        )
    stale = sorted(n for n, p in programs.items() if p.get("hash_mismatches"))
    if stale:
        lines.append(
            "PGO profile does not match the source (hash mismatches): "
            + ", ".join(f"{n} ({programs[n]['hash_mismatches']})" for n in stale)
        )
    return lines


def snapshot_compiler(
    config: Config, store: ArtifactStore, allow_dirty: bool, unpacked: Path
) -> None:
    """Copy the compiler of an llpc configuration into the store, under the
    hash of its files, and compile from that copy, unpacked in `unpacked`,
    a directory of the run: edits to the checkout while the run goes on do
    not reach it, and every build of the run is made by the same code. A
    checkout with uncommitted changes is refused unless `allow_dirty`
    (--allow-dirty); its snapshot holds the changes and keys the cache like
    any other."""
    dirty = checkout_dirty(config.root)
    if dirty and not allow_dirty:
        status = host_output(
            ["git", "status", "--porcelain", "--untracked-files=all"], config.root
        )
        fail(
            f"{config.root}: checkout has staged, modified or untracked files "
            f"(--allow-dirty compiles them):\n{status}"
        )
    revision = host_output(["git", "rev-parse", "HEAD"], config.root)
    files = compiler_files(config.root, dirty=dirty)
    source_sha256 = digest(sorted(files.items()))
    prepare = functools.partial(compile_bytecode, compiler_python(config.root))
    if store.link_tree("llpc_source.tar", source_sha256, unpacked, prepare):
        count_use("llpc_source.tar", True)
    else:
        with store.archive("llpc_source.tar", source_sha256, unpacked) as (
            path,
            cached,
        ):
            if not cached:
                for name in files:
                    target = path / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(config.root / name, target)
                if "cg_test.py" not in files:
                    shutil.copyfile(config.root / "cg_test.py", path / "cg_test.py")
        # Its tree, for this run and the next ones; this run's unpacked
        # copy if that fails.
        if not store.link_tree("llpc_source.tar", source_sha256, unpacked, prepare):
            with store.archive("llpc_source.tar", source_sha256, unpacked):
                pass
    if host_output(["git", "rev-parse", "HEAD"], config.root) != revision:
        fail("compiler revision changed while taking benchmark snapshot")
    config.source_revision = revision
    config.source = unpacked
    config.source_sha256 = source_sha256
    config.dirty = dirty


def compile_bytecode(python: Path, tree: Path) -> None:
    """Write the bytecode of the modules in the compiler snapshot `tree`
    next to them, for the interpreter `python` that runs them, so that the
    runs that link the snapshot link it too rather than each writing its
    own. Best effort: whatever this leaves out or another interpreter
    needs, its run writes, as before."""
    options = ["-q", "-j", "0", "--invalidation-mode", "timestamp"]
    subprocess.run(
        [str(python), "-I", "-m", "compileall", *options, str(tree)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def compiler_python(root: Path) -> Path:
    python = root / ".venv" / "bin" / "python"
    return python if python.exists() else Path(sys.executable)


@functools.cache
def python_identity(python: Path) -> dict[str, str]:
    """The actual interpreter, without its checkout-specific executable path."""
    return {
        "binary_sha256": file_hash(python.resolve()),
        # The installation, whose standard library the binary need not name.
        "prefix": str(python.resolve().parent.parent),
        "version": checked_run([str(python), "--version"]),
    }


def compiler_identity(config: Config) -> dict[str, object]:
    source = config.source_sha256 or compiler_source_hash(config.root)
    if config.remote and (endpoint := os.environ.get("LLPC_SERVER")):
        return server_info(
            endpoint,
            source,
            root=config.root,
            revision=config.source_revision or None,
            pristine=not config.dirty if config.source is not None else None,
        )
    return {
        "source_sha256": source,
        "python": python_identity(compiler_python(config.root)),
    }


def assembly_environment(config: Config) -> dict[str, str]:
    """What of the environment the compiler of `config` reads: llpc the
    interpreter's settings, llc variables of LLVM's. Not PATH: llc is named
    by its resolved path in the key, llpc runs no other program, and PATH
    differs between shells that run the same compilers."""
    prefix = "PYTHON" if config.kind == "llpc" else "LLVM_"
    return {name: value for name, value in CLANG_ENV.items() if name.startswith(prefix)}


def assembly_key(config: Config, ll: Path) -> dict[str, object]:
    if config.kind == "llpc":
        identity: object = compiler_identity(config)
        flags = list(config.args)
    else:
        identity = tool_version("llc")
        flags = list(LLC_OPTIONS)
    harness = code_identity(_compile_assembly)
    # Reuse the fingerprint from before deadlines moved out of the recipe.
    # A change to the recipe or its dependencies still changes the key.
    if harness == "14e1a19158b84fb017cf2058a8ff921f036240d782573de661794c19b309440f":
        harness = "4bf53ae57b8f0330122ad313e4df33cac4fa931b790dd7c015952f18636dafd8"
    return {
        "compiler": config.kind,
        "identity": identity,
        "ir": file_hash(ll),
        "environment_sha256": digest(assembly_environment(config)),
        "flags": flags,
        "harness": harness,
    }


def local_llpc_limit() -> float:
    """Leave headroom for long units and stretch the deadline under load."""
    return COMPILE_TIMEOUT * max(2.0, load_factor()[0])


def compile_assembly(config: Config, ll: Path, out: Path) -> None:
    _compile_assembly(config, ll, out, local_llpc_limit, COMPILE_TIMEOUT)


def _compile_assembly(
    config: Config,
    ll: Path,
    out: Path,
    local_timeout: Callable[[], float],
    remote_timeout: float,
) -> None:
    if (
        config.kind == "llpc"
        and config.remote
        and (endpoint := os.environ.get("LLPC_SERVER"))
    ):
        source = config.source_sha256 or compiler_source_hash(config.root)
        result = compile_remote(
            endpoint,
            source,
            ll.read_text(encoding="utf-8", errors="surrogateescape"),
            list(config.args),
            timeout=remote_timeout,
            revision=config.source_revision
            or host_output(["git", "rev-parse", "HEAD"], config.root),
            pristine=not config.dirty
            if config.source is not None
            else not checkout_dirty(config.root),
        )
        if result.returncode == 0:
            out.write_bytes(result.stdout.encode("utf-8", errors="surrogateescape"))
    elif config.kind == "llpc":
        python = compiler_python(config.root)
        command = [str(python), "cg_test.py", *config.args, "-o", str(out), str(ll)]
        result = run(command, cwd=config.source or config.root, timeout=local_timeout())
    else:
        result = run(["llc", *LLC_OPTIONS, "-o", str(out), str(ll)])
    if result.returncode:
        lines = (result.stderr or result.stdout).strip().splitlines() or ["failed"]
        raise RuntimeError(lines[-1][:200])


def assembly(
    benchmark: Benchmark,
    config: Config,
    ll: Path,
    build: Path,
    work_name: str = "work",
) -> Path:
    """Compile remotely or, when opted in, retry admission rejections locally.

    Restart the artifact transaction under the local compiler's cache key;
    an assembly compiled locally must never be published under a remote key.
    """
    try:
        return _assembly(benchmark, config, ll, build, work_name)
    except AdmissionRejectedError:
        if (
            config.kind != "llpc"
            or not config.remote
            or os.environ.get("LLPC_REMOTE_FALLBACK") != "local"
        ):
            raise
        return _assembly(
            benchmark, dataclasses.replace(config, remote=False), ll, build, work_name
        )


def _assembly(
    benchmark: Benchmark,
    config: Config,
    ll: Path,
    build: Path,
    work_name: str = "work",
) -> Path:
    """Reuse assembly by compiler identity, options, and IR contents."""
    store = ArtifactStore(build)
    key = assembly_key(config, ll)
    name = benchmark_directory(benchmark)
    out = build / work_name / config.label / name / (ll.stem + ".s")
    with store.file("s", key, pin=out) as (path, reused):
        if not reused:
            compile_assembly(config, ll, path)
            if assembly_key(config, ll) != key:
                fail("compiler or IR changed while building assembly")
    return out


def distinct_assembly(
    benchmarks: list[Benchmark],
    configs: list[Config],
    irs: dict[str, list[Path] | str],
    build: Path,
) -> list[tuple[Config, Path, object]]:
    """The assembly entries the run needs and the cache does not have, each
    once, as `(configuration, IR, key)`.

    The workloads of one program share its units (CPython's 26, a SPEC
    program's inputs), and the store takes no locks: programs built side by
    side would each compile the units the others are compiling."""
    store = ArtifactStore(build)
    hashes: dict[tuple[int, int], str] = {}
    seen: set[Path] = set()
    missing: list[tuple[Config, Path, object]] = []
    for config in configs:
        if config.kind == "gcc":
            continue
        base = assembly_key(config, Path(os.devnull))
        for benchmark in benchmarks:
            lls = irs[benchmark.name]
            if isinstance(lls, str):
                continue
            for ll in lls:
                status = ll.stat()
                inode = status.st_dev, status.st_ino
                if inode not in hashes:
                    hashes[inode] = file_hash(ll)
                key = {**base, "ir": hashes[inode]}
                entry = store.path("s", key)
                if entry not in seen:
                    seen.add(entry)
                    if not entry.exists():
                        missing.append((config, ll, key))
    return missing


# The seconds this run spent compiling a unit, by configuration and IR
# file: every program that has the unit reports them (unit_seconds()).
UNIT_SECONDS: dict[tuple[str, int, int], float] = {}


def unit_identity(config: Config, ll: Path) -> tuple[str, int, int]:
    status = ll.stat()
    return config.label, status.st_dev, status.st_ino


def unit_seconds(config: Config, lls: list[Path]) -> float:
    """What compiling these units took in this run, zero for those the
    cache had."""
    return sum(UNIT_SECONDS.get(unit_identity(config, ll), 0.0) for ll in lls)


def compile_distinct(task: tuple[Config, Path, object], build: Path) -> bool:
    """Make one assembly entry; False if that failed. A unit that fails is
    left to the build of its program, which reports the error."""
    config, ll, key = task
    start = time.monotonic()
    try:
        with ArtifactStore(build).file("s", key) as (path, reused):
            if not reused:
                compile_assembly(config, ll, path)
                UNIT_SECONDS[unit_identity(config, ll)] = time.monotonic() - start
    except RuntimeError:
        return False
    return True


def unit_job_name(ll: Path, owners: dict[Path, Benchmark]) -> tuple[str, str]:
    """The progress name of compiling `ll`, `PROGRAM:FILE`, and its suite."""
    owner = owners.get(ll)
    if owner is None:
        return ll.name, ""
    return f"{owner.name}:{ll.name}", suite_of(owner)


def compile_tracked(
    task: tuple[Config, Path, object], build: Path, owners: dict[Path, Benchmark]
) -> None:
    """`compile_distinct()` as an asm-compile job."""
    config, ll, _key = task
    name, suite = unit_job_name(ll, owners)
    with TRACKER.job(
        "asm-compile",
        name,
        config=config.label,
        suite=suite,
        remote=compiles_remotely(config),
    ) as job:
        job.failed = not compile_distinct(task, build)


def compiles_remotely(config: Config) -> bool:
    """Whether `compile_assembly()` sends the units of `config` to
    LLPC_SERVER rather than compiling them here."""
    return (
        config.kind == "llpc" and config.remote and bool(os.environ.get("LLPC_SERVER"))
    )


def compile_units(
    missing: list[tuple[Config, Path, object]],
    build: Path,
    build_jobs: int,
    remote_jobs: int,
    owners: dict[Path, Benchmark] | None = None,
) -> None:
    """`compile_distinct()` for every task of `missing`, in their order: at
    most `remote_jobs` requests to LLPC_SERVER in flight and, beside them,
    at most `build_jobs` compilations here. `owners` names a program of
    each IR file, for the progress status."""
    owners = owners or {}
    remote = [task for task in missing if compiles_remotely(task[0])]
    local = [task for task in missing if not compiles_remotely(task[0])]
    TRACKER.queue(
        "asm-compile",
        [(unit_job_name(ll, owners)[0], config.label) for config, ll, _ in missing],
    )
    make = functools.partial(compile_tracked, build=build, owners=owners)
    with (
        ThreadPoolExecutor(remote_jobs, thread_name_prefix="remote") as requests,
        ThreadPoolExecutor(build_jobs, thread_name_prefix="build") as here,
    ):
        done = [requests.submit(make, task) for task in remote]
        done += [here.submit(make, task) for task in local]
        for future in done:
            future.result()


def gcc_tool(name: str) -> str:
    return str(Path(str(GCC["store"])) / "bin" / name)


def gcc_command(unit: Unit, march: str, config: Config) -> list[str]:
    """How the gcc configuration compiles `unit`, without input and output:
    with the flags its IR is made with, less those only clang knows, and
    then the configuration's @ARG options, which can override them. C is
    clang's default standard unless the unit names one: GCC 15 defaults to
    C23, where `int f()` declares a function without parameters."""
    return [
        gcc_tool("g++" if unit.is_cxx else "gcc"),
        *SUITE_FLAGS,
        *([] if unit.is_cxx else [GCC_C_STANDARD]),
        *march_flags(march),
        *(flag for flag in unit.flags if flag not in CLANG_ONLY_FLAGS),
        *config.args,
    ]


def gcc_sources(command: list[str], source: Path) -> list[tuple[str, str]]:
    """The contents of `source` and of the headers gcc reads for it."""
    result = run(
        [*command, "-M", "-MT", "bench", str(source)],
        env=GCC_ENV,
        timeout=COMPILE_TIMEOUT,
    )
    if result.returncode:
        raise RuntimeError(f"gcc dependency scan: {result.stderr.strip()[-300:]}")
    paths = shlex.split(result.stdout.replace("\\\n", "").partition(":")[2])
    return [(path, file_hash(Path(path))) for path in sorted(set(paths))]


def gcc_assembly_key(unit: Unit, command: list[str], march: str) -> dict[str, object]:
    return {
        "compiler": "gcc",
        "store": GCC["store"],
        "identity": gcc_version(Path(command[0]).name),
        "command": command[1:],
        "sources": gcc_sources(command, unit.source),
        "native_cpu": native_cpu(march),
        "environment_sha256": digest(tool_environment(GCC_ENV)),
        "harness": code_identity(gcc_command),
    }


def gcc_assembly(
    benchmark: Benchmark,
    config: Config,
    unit: Unit,
    stem: str,
    build: Path,
    march: str,
    work_name: str = "work",
) -> Path:
    """Compile `unit` from its source with gcc, reusing assembly by gcc's
    identity, its command and the contents of the source and its headers.
    `stem` names the file as the IR of the unit is named, so the program
    is named as in the other configurations."""
    if unit.source.suffix == ".ll":
        raise RuntimeError("gcc compiles C and C++ sources, not LLVM IR")
    command = gcc_command(unit, march, config)
    store = ArtifactStore(build)
    key = gcc_assembly_key(unit, command, march)
    name = benchmark_directory(benchmark)
    out = build / work_name / config.label / name / f"{stem}.s"
    with store.file("s", key, pin=out) as (path, reused):
        if not reused:
            result = run(
                [*command, "-S", "-o", str(path), str(unit.source)],
                env=GCC_ENV,
                timeout=COMPILE_TIMEOUT,
            )
            if result.returncode:
                raise RuntimeError(f"gcc: {result.stderr.strip()[-300:]}")
            if gcc_assembly_key(unit, command, march) != key:
                fail("gcc or the sources changed while building assembly")
    return out


_HOT_SECTION = re.compile(rb'^\s*\.section\s+"?\.text\.hot\.', re.MULTILINE)


def has_hot_section(asms: list[Path]) -> bool:
    """Whether a profile put functions of the program into `.text.hot.`."""
    return any(_HOT_SECTION.search(asm.read_bytes()) for asm in asms)


def padded(asm: Path, offset: int, hot: bool = False) -> Path:
    """`asm`, the first unit of a program, with `offset` bytes nothing
    executes at the start of `.text`, or with `hot` of `.text.hot.`: the
    linker places that in front of `.text`, so this moves both."""
    if offset == 0:
        return asm
    text = asm.read_bytes()
    match = re.search(rb"^\s*\.text\s*$", text, re.MULTILINE)
    padding = f"\t.skip\t{offset}, 0xcc\n".encode("ascii")
    if hot:
        text = b'\t.section\t.text.hot.,"ax",@progbits\n' + padding + text
    elif match is None:
        text = b"\t.text\n" + padding + text
    else:
        end = match.end()
        text = text[:end] + b"\n" + padding[:-1] + text[end:]
    out = asm.with_name(f"{asm.stem}.pad{offset}.s")
    out.write_bytes(text)
    return out


def assembler(benchmark: Benchmark, gcc: bool) -> str:
    """What link() assembles with: gcc's GNU as for gcc's output, which it
    is written for, else the program's clang."""
    return gcc_tool("gcc") if gcc else compiler(benchmark)


def assemble_command(
    benchmark: Benchmark, asm: str, obj: str, *, gcc: bool
) -> list[str]:
    """The assembly command; callers use placeholders for paths in keys."""
    return [assembler(benchmark, gcc), "-c", "-o", obj, asm]


def assemble_unit(benchmark: Benchmark, asm: Path, obj: Path, *, gcc: bool) -> None:
    """Assemble into a private object, never overwriting a pinned entry."""
    obj.unlink(missing_ok=True)
    assembled = run(
        assemble_command(benchmark, str(asm), str(obj), gcc=gcc),
        env=GCC_ENV if gcc else None,
    )
    if assembled.returncode:
        raise RuntimeError(f"assemble: {assembled.stderr.strip()[-200:]}")


def assemble(
    benchmark: Benchmark,
    asms: list[Path],
    directory: Path,
    *,
    gcc: bool = False,
    state: Path | None = None,
) -> list[Path]:
    """Assemble `asms` into `directory` as `unit-N.o`, N their position.
    Stable object names keep random clang temporary names out of ELF STT_FILE
    symbols. With `state`, each unit reuses a SHA-checked, content-addressed
    object independently of the other units and their positions. Corrupt or
    missing entries are reassembled, using the image cache's publication and
    pinning (doc/bench.md, "Linked images")."""
    directory.mkdir(exist_ok=True)
    store = ArtifactStore(state) if state is not None else None
    objects = []
    for index, asm in enumerate(asms):
        obj = directory / f"unit-{index}.o"
        key = None
        if store is not None:
            key = {
                "object": object_key(benchmark, [asm], gcc=gcc),
                "harness": code_identity(assemble_unit),
            }
            if cached_content(store, key, obj, manifest="object", content="o"):
                count_use("object", True)
                objects.append(obj)
                continue
        assemble_unit(benchmark, asm, obj, gcc=gcc)
        if store is not None:
            publish_content(store, key, obj, manifest="object", content="o")
        objects.append(obj)
    return objects


def link_command(
    benchmark: Benchmark, objects: list[str], exe: str, *, relocations: bool
) -> list[str]:
    return [
        compiler(benchmark),
        "-o",
        exe,
        *objects,
        *benchmark.libraries,
        "-lm",
        *(["-Wl,--emit-relocs"] if relocations else []),
    ]


def object_key(benchmark: Benchmark, asms: list[Path], *, gcc: bool) -> object:
    """What decides the objects link() makes of `asms`: their contents in
    order, the assembler and the environment it runs in. Neither clang nor
    GNU as records the name of its input unless the assembly says so with
    `.file`, which is content; a padded variant is other content."""
    return {
        "assembly": [file_hash(asm) for asm in asms],
        "assembler": (
            {"store": GCC["store"], **gcc_version("gcc")}
            if gcc
            else tool_version(assembler(benchmark, gcc))
        ),
        "environment_sha256": digest(tool_environment(GCC_ENV if gcc else CLANG_ENV)),
        "command": assemble_command(benchmark, "ASSEMBLY", "OBJECT", gcc=gcc)[1:],
    }


def link_key(
    benchmark: Benchmark, asms: list[Path], *, relocations: bool, gcc: bool
) -> object:
    """What decides the executable link() makes of `asms`: the objects, the
    linking driver, its environment (Nix's wrapper flags, which choose the
    C library, and PATH) and its command without paths, and the contents
    of every library given as a file; a library given as a flag (`-lz`) is
    named, as the toolchain's own are, by the environment that finds it."""
    return {
        "objects": object_key(benchmark, asms, gcc=gcc),
        "linker": tool_version(compiler(benchmark)),
        "environment_sha256": digest(tool_environment(CLANG_ENV)),
        "command": link_command(
            benchmark,
            [f"unit-{index}.o" for index in range(len(asms))],
            "PROGRAM",
            relocations=relocations,
        )[1:],
        "library_files": [
            (library, file_hash(Path(library)))
            for library in benchmark.libraries
            if not library.startswith("-") and Path(library).is_file()
        ],
        "harness": code_identity(assemble, link_command),
    }


def cached_content(
    store: ArtifactStore,
    key: object,
    out: Path,
    *,
    manifest: str,
    content: str,
) -> bool:
    """Pin a manifest's content after verifying its SHA-256; False on a miss
    or corruption. Objects and linked images share publication and GC rules."""
    entry = store.path(manifest, key)
    try:
        sha256 = json.loads(entry.read_text())["sha256"]
    except (FileNotFoundError, ValueError, KeyError, TypeError):
        return False
    bench_cache.touch(entry)
    if not bench_cache.pin(store.path(content, sha256), out):
        return False
    if file_hash(out) != sha256:
        print(
            f"warning: {out.name}: the cached {content} differs from its hash; "
            "rebuilding",
            file=sys.stderr,
        )
        out.unlink()
        return False
    return True


def publish_content(
    store: ArtifactStore,
    key: object,
    source: Path,
    *,
    manifest: str,
    content: str,
) -> None:
    """Publish content first, then its input-key manifest, atomically and
    without locks. Replacing a corrupt entry leaves older pins untouched."""
    sha256 = file_hash(source)
    entry = store.path(content, sha256)
    store.data.mkdir(parents=True, exist_ok=True)
    temporary = bench_cache.temporary_name(entry)
    try:
        _link_file(str(source), str(temporary))
        os.replace(temporary, entry)
    finally:
        temporary.unlink(missing_ok=True)
    with store.file(manifest, key, refresh=True) as (path, _reused):
        path.write_text(json.dumps({"sha256": sha256}))


def cached_image(store: ArtifactStore, key: object, exe: Path) -> bool:
    """Pin a SHA-checked image and restore executable mode after a copy."""
    if not cached_content(store, key, exe, manifest="link", content="exe"):
        return False
    if not os.access(exe, os.X_OK):
        exe.chmod(0o755)
    return True


def link(
    benchmark: Benchmark,
    asms: list[Path],
    *,
    relocations: bool = False,
    gcc: bool = False,
    state: Path | None = None,
) -> Path:
    """Link the assembly of all translation units; the first one's name,
    without suffix, names the program, so padded variants get their own.
    `relocations` keeps the relocations in a separate `PROGRAM.relocs`, the
    input BOLT needs; the loaded code is the same. `gcc` assembles gcc's
    output with gcc, that is GNU as, which it is written for; linking is
    the same for every configuration.

    With `state`, the image is an entry of its cache: a `link` entry keyed
    by everything that decides the image (`link_key()`) names it by its
    SHA-256, and the image is the `exe` entry of that hash, which `exe`
    then hard-links; it is checked against the hash on every use. A miss,
    or an image that differs, reuses or assembles the objects and links
    (doc/bench.md, "Linked images"). The objects are then in
    `PROGRAM.objects`; a hit has none."""
    exe = asms[0].with_suffix("")
    if relocations:
        exe = exe.with_name(exe.name + ".relocs")
    directory = exe.with_name(exe.name + ".objects")
    store = ArtifactStore(state) if state is not None else None
    key = None
    if store is not None:
        key = link_key(benchmark, asms, relocations=relocations, gcc=gcc)
        if cached_image(store, key, exe):
            count_use("link", True)
            shutil.rmtree(directory, ignore_errors=True)
            return exe
    # The linker may write into the file in place, and `exe` may be a link
    # of an image entry.
    exe.unlink(missing_ok=True)
    objects = assemble(benchmark, asms, directory, gcc=gcc, state=state)
    result = run(
        link_command(
            benchmark, [str(obj) for obj in objects], str(exe), relocations=relocations
        )
    )
    if result.returncode:
        raise RuntimeError(f"link: {result.stderr.strip()[-200:]}")
    if store is not None:
        publish_content(store, key, exe, manifest="link", content="exe")
    return exe


def distinct_links(
    programs: list[tuple[Benchmark, list[Path], bool]], build: Path
) -> list[tuple[Benchmark, list[Path], bool]]:
    """The links the run needs and the cache does not have, each once: of
    `(program, assembly, gcc)`, the first of each link key whose entry is
    missing.

    The workloads of one program link the same image (openssl's, a SPEC
    program's inputs), and the store takes no locks: workloads run side by
    side would each link it while the others are linking it. A program
    whose assembly cannot be read is left to its measure()."""
    store = ArtifactStore(build)
    seen: set[Path] = set()
    missing = []
    for benchmark, asms, gcc in programs:
        try:
            key = link_key(benchmark, asms, relocations=False, gcc=gcc)
        except OSError:
            # Left to measure(), which reports it.
            continue
        entry = store.path("link", key)
        if entry not in seen:
            seen.add(entry)
            if not entry.exists():
                missing.append((benchmark, asms, gcc))
    return missing


def link_distinct(
    task: tuple[Benchmark, list[Path], bool],
    build: Path,
    code_padding: bool | None = None,
) -> None:
    """Make the link entry of one task of `distinct_links()` and, unless
    `code_padding` is None, the code sizes entry of `--code-bytes` from its
    objects, which a later hit of the link removes. A link that fails is
    left to the program's measure(), which reports the error."""
    benchmark, asms, gcc = task
    with contextlib.suppress(RuntimeError):
        exe = link(benchmark, asms, gcc=gcc, state=build)
        if code_padding is not None:
            object_code_sizes(
                benchmark, asms, exe, gcc=gcc, padding=code_padding, state=build
            )


def object_code_sizes(
    benchmark: Benchmark,
    asms: list[Path],
    exe: Path,
    *,
    gcc: bool = False,
    padding: bool = False,
    state: Path | None = None,
) -> dict[str, asm_summary.CodeSize]:
    """The code of the objects `link()` made `exe` of from `asms`, the
    program's own functions, by function: instructions and bytes, without
    padding unless `padding`. With `state`, they are an entry of its cache,
    keyed by the objects; a miss after a cached link restores their cached
    objects, assembling only missing or corrupt units."""
    if state is None:
        return _object_code_sizes(benchmark, asms, exe, gcc=gcc, padding=padding)
    key = {
        "objects": object_key(benchmark, asms, gcc=gcc),
        "objdump": tool_version("objdump"),
        "padding": padding,
        "harness": code_identity(_object_code_sizes),
    }
    with ArtifactStore(state).file("code_sizes", key) as (path, reused):
        if not reused:
            sizes = _object_code_sizes(
                benchmark, asms, exe, gcc=gcc, padding=padding, state=state
            )
            path.write_text(
                json.dumps(
                    {name: [size.insts, size.bytes] for name, size in sizes.items()}
                )
            )
        rows = json.loads(path.read_text())
    return {name: asm_summary.CodeSize(*row) for name, row in rows.items()}


def _object_code_sizes(
    benchmark: Benchmark,
    asms: list[Path],
    exe: Path,
    *,
    gcc: bool,
    padding: bool,
    state: Path | None = None,
) -> dict[str, asm_summary.CodeSize]:
    directory = exe.with_name(exe.name + ".objects")
    objects = [directory / f"unit-{index}.o" for index in range(len(asms))]
    if not all(obj.is_file() for obj in objects):
        objects = assemble(benchmark, asms, directory, gcc=gcc, state=state)
    result = run(["objdump", "-d", "--insn-width=15", *map(str, objects)])
    if result.returncode:
        raise RuntimeError(f"objdump: {result.stderr.strip()[-200:]}")
    return asm_summary.code_sizes(
        asm_summary.objdump_rows(result.stdout), padding=padding
    )


def static_counts(asms: list[Path]) -> dict[str, int]:
    functions = asm_summary.summarize(
        row
        for asm in asms
        for row in asm_summary.assembly_rows(
            asm.read_text(encoding="utf-8", errors="surrogateescape"),
            include_unscoped=True,
        )
    )
    total = asm_summary.total(functions.values())
    return {"insts": total.insts, "jmp": total.jmp, "rsp": total.rsp}


# ----------------------------------------------------------------- measuring


def parse_cpu_list(text: str) -> list[int]:
    """Linux sysfs CPU ranges, such as `0-3,8,10-11`."""
    result: list[int] = []
    for part in text.strip().split(","):
        low, _, high = part.partition("-")
        result.extend(range(int(low), int(high or low) + 1))
    return result


def _cpu_list(pmu: str) -> list[int]:
    """The CPUs of a hybrid PMU (`cpu_core`, `cpu_atom`), none if absent."""
    path = Path(f"/sys/devices/{pmu}/cpus")
    return parse_cpu_list(path.read_text(encoding="utf-8")) if path.exists() else []


def cpu_activity(cpus: set[int]) -> dict[int, float]:
    """A short load snapshot, used only to choose a perf core after building."""
    before = {cpu: cpu_ticks([cpu]) for cpu in cpus}
    time.sleep(0.2)
    loads = {}
    for cpu in cpus:
        busy, total = cpu_ticks([cpu])
        delta = total - before[cpu][1]
        loads[cpu] = (busy - before[cpu][0]) / delta if delta else 0.0
    return loads


def pick_cpu(core: str, cpu: int | None) -> tuple[int | None, str]:
    """Choose a quiet physical core of the requested kind within the launch
    affinity. Keep it fixed across configurations; sibling monitoring still
    detects activity that starts after the selection snapshot."""
    kinds = {"p": "cpu_core", "e": "cpu_atom"}
    if cpu is not None:
        online = Path("/sys/devices/system/cpu/online")
        if cpu < 0 or (
            online.exists()
            and cpu not in parse_cpu_list(online.read_text(encoding="utf-8"))
        ):
            fail(f"CPU {cpu} is not online")
        pmu = next((pmu for pmu in kinds.values() if cpu in _cpu_list(pmu)), "")
        return cpu, pmu
    if core == "any":
        return None, ""
    pmu = kinds[core]
    typed = _cpu_list(pmu)
    if not typed:
        if core == "e":
            fail("no E-core PMU is reported; use --core=p/any or --cpu")
        pmu = ""  # A non-hybrid machine: ordinary hardware counters.
    allowed = set(os.sched_getaffinity(0))
    candidates = allowed.intersection(typed) if typed else allowed
    if not candidates:
        fail(
            f"no {core.upper()}-core CPU in launch affinity; "
            "broaden taskset or use --cpu"
        )
    # One representative per physical core; do not accidentally prefer an
    # idle SMT thread whose sibling is busy. Lower logical IDs break ties.
    representatives = sorted(
        cpu
        for cpu in candidates
        if not any(other < cpu for other in siblings(cpu) if other in candidates)
    )
    physical = {cpu: {cpu, *siblings(cpu)} for cpu in representatives}
    loads = cpu_activity(set().union(*physical.values()))
    scores = {
        cpu: (
            max(loads[c] for c in members),
            sum(loads[c] for c in members),
            cpu == 0,
            cpu,
        )
        for cpu, members in physical.items()
    }
    selected = min(representatives, key=scores.__getitem__)
    if scores[selected][0] > DISTURBED:
        print(
            f"warning: no idle {core.upper()} core; selected CPU {selected} "
            f"has {scores[selected][0]:.0%} observed activity; "
            "wait for a quiet machine",
            file=sys.stderr,
        )
    return selected, pmu


def timing_affinity(cpu: int | None) -> set[int]:
    """Where the controller may run without sharing the measurement core."""
    allowed = set(os.sched_getaffinity(0))
    return allowed if cpu is None else allowed.difference({cpu, *siblings(cpu)})


@contextmanager
def reserve_perf_core(cpu: int | None) -> Iterator[None]:
    """Move this controller off both SMT threads; the taskset child alone
    expands its affinity to the selected measurement CPU. Restore on errors."""
    original = set(os.sched_getaffinity(0))
    remaining = timing_affinity(cpu)
    changed = bool(remaining) and remaining != original
    if not remaining:
        print(
            "warning: launch affinity contains only the measurement core; "
            "the harness cannot move off it; broaden taskset",
            file=sys.stderr,
        )
    if changed:
        os.sched_setaffinity(0, remaining)
    try:
        yield
    finally:
        if changed:
            os.sched_setaffinity(0, original)


def describe_perf_cpu(cpu: int | None, pmu: str) -> str:
    if cpu is None:
        return "perf unpinned (--core=any): P/E cores may mix; no sibling isolation"
    kind = {"cpu_core": "P-core", "cpu_atom": "E-core"}.get(pmu, "generic core")
    others = siblings(cpu)
    return (
        f"perf CPU {cpu} ({kind}), SMT siblings {others or 'none'}; "
        f"controller affinity: {sorted(timing_affinity(cpu)) or 'unchanged'}"
    )


def _input_text(benchmark: Benchmark) -> str:
    if benchmark.numbers:
        return numbers_text(benchmark.numbers)
    if benchmark.stdin:
        return benchmark.stdin.read_text(encoding="utf-8", errors="surrogateescape")
    return ""


class RunTimeoutError(RuntimeError):
    """A run without a result within its limit: slow, not wrong."""


def load_factor() -> tuple[float, float, int]:
    """How much the machine's load stretches a run, with the one-minute
    load average and the number of CPUs it compares to."""
    load = os.getloadavg()[0]
    cpus = os.cpu_count() or 1
    return min(TIMEOUT_LOAD_CAP, max(1.0, load / cpus)), load, cpus


def run_limit(benchmark: Benchmark) -> float:
    """The seconds a native run of `benchmark` may take: the fixed limit, or
    a multiple of its first run's time, stretched by the load."""
    base = float(RUN_TIMEOUT)
    if benchmark.reference_seconds is not None:
        base = max(base, TIMEOUT_REFERENCE_FACTOR * benchmark.reference_seconds)
    return base * load_factor()[0]


def timeout_error(benchmark: Benchmark, limit: float) -> RunTimeoutError:
    """The error of a run that `limit` cut off, which says whether the
    machine was busy: then the program is probably fine, only slowed down."""
    _, load, cpus = load_factor()
    reason = "timeout under load" if load > 0.75 * cpus else "timeout"
    return RunTimeoutError(
        f"{reason}: {benchmark.name} gave no result within {limit:.0f} s "
        f"(load average {load:.1f} on {cpus} CPUs); not a wrong result"
    )


def no_core_command(command: list[str]) -> list[str]:
    """Limit cores in the child without preexec_fn in a multithreaded parent.

    Valgrind respects RLIMIT_CORE too, so a crashed profile cannot leave a
    vgcore file in the source checkout. prlimit comes with Linux util-linux,
    like the taskset used for perf pinning.
    """
    return ["prlimit", "--core=0", "--", *command]


def run_with_input(
    benchmark: Benchmark,
    command: list[str],
    capture: bool,
    timeout: float | None = None,
    env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    """Run `command` in the benchmark's directory, with its reference input,
    if any, on stdin; capture stdout only if asked, stderr always. An input
    file is stdin itself, as the suite's timeit gives it: a program may seek
    on it, which a pipe does not allow. Without `timeout`, the limit is
    `run_limit()`; a run it cuts off raises `RunTimeoutError`."""
    limit = run_limit(benchmark) if timeout is None else timeout
    try:
        return _run_with_input(benchmark, no_core_command(command), capture, limit, env)
    except subprocess.TimeoutExpired as error:
        raise timeout_error(benchmark, limit) from error


def _run_with_input(
    benchmark: Benchmark,
    command: list[str],
    capture: bool,
    timeout: float,
    env: dict[str, str] | None,
) -> subprocess.CompletedProcess[str]:
    env = execution_environment(benchmark) if env is None else env
    if benchmark.stdin and not benchmark.numbers:
        with benchmark.stdin.open("rb") as stdin:
            return subprocess.run(
                command,
                stdin=stdin,
                stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                # Some programs write binary output (ray's image); keep its bytes.
                errors="surrogateescape",
                timeout=timeout,
                cwd=benchmark.run_directory,
                env=env,
            )
    return subprocess.run(
        command,
        input=_input_text(benchmark),
        stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        errors="surrogateescape",
        timeout=timeout,
        cwd=benchmark.run_directory,
        env=env,
    )


def execute(benchmark: Benchmark, exe: Path, prefix: tuple[str, ...] = ()) -> str:
    """What the test suite compares: stdout, then `exit N` on a line. For a
    MultiSource program, as the suite's timeit writes it: stdout and stderr
    in one file, then `exit N` without a newline added before it. `prefix`
    runs the program through a command, such as `setarch -R`."""
    start = time.monotonic()
    if benchmark.external_build is not None:
        for command in benchmark.verify_commands:
            if Path(command[0]).name not in ("diff", "fpcmp", "fpcmp-target"):
                continue
            # File comparisons are REF OUT; with %o first, OUT is stdout.
            output_file = command[-2] if command[-2] == "%o" else command[-1]
            if output_file != "%o":
                Path(output_file).unlink(missing_ok=True)
    if benchmark.multi_units:
        # Bytes, not text: some write binary data, whose \r\n text mode would
        # translate. The input file is stdin itself, which a program may seek,
        # and the output a file, as timeit makes it: ALAC seeks back in it to
        # fill in the sizes of its chunks.
        limit = run_limit(benchmark)
        with (
            (benchmark.stdin or Path(os.devnull)).open("rb") as stdin,
            tempfile.TemporaryFile() as stdout,
        ):
            try:
                result = subprocess.run(
                    no_core_command([*prefix, str(exe), *benchmark.args]),
                    stdin=stdin,
                    stdout=stdout,
                    stderr=subprocess.STDOUT,
                    timeout=limit,
                    cwd=benchmark.run_directory,
                    env=execution_environment(benchmark),
                )
            except subprocess.TimeoutExpired as error:
                raise timeout_error(benchmark, limit) from error
            stdout.seek(0)
            data = stdout.read()
        output = data.decode("utf-8", errors="surrogateescape")
        output += f"exit {result.returncode}\n"
    else:
        result = run_with_input(
            benchmark, [*prefix, str(exe), *benchmark.args], capture=True
        )
        output = result.stdout
        if output and not output.endswith("\n"):
            output += "\n"
        output += f"exit {result.returncode}\n"
    if benchmark.reference_seconds is None:
        benchmark.reference_seconds = time.monotonic() - start
    return output


def check_output(benchmark: Benchmark, output: str, expected: str | None) -> str | None:
    """Why `output` is wrong, or None. The suite's `fpcmp` checks a program
    whose test uses it, with the tolerance the test gives, against the
    reference, after replacing the output by its MD5 where the test hashes it;
    anything else must equal `expected`. A program without a check has to
    exit with 0."""
    if benchmark.external_build is not None:
        return check_external_output(benchmark, output)
    if benchmark.exit_status_only:
        if output.endswith("exit 0\n"):
            return None
        return "exit status " + output.rsplit("exit ", 1)[1].strip()
    if benchmark.fpcmp is None or benchmark.reference is None:
        if expected is None or output == expected:
            return None
        return "output differs from " + (
            "reference" if benchmark.reference else "the first configuration"
        )
    data = output.encode("utf-8", errors="surrogateescape")
    if benchmark.hash_output:
        data = (hashlib.md5(data).hexdigest() + "\n").encode()  # noqa: S324
    with tempfile.NamedTemporaryFile(suffix=".out") as file:
        file.write(data)
        file.flush()
        result = run(
            [
                str(benchmark.fpcmp_tool or SUITE_BUILD / "tools" / "fpcmp-target"),
                *benchmark.fpcmp,
                file.name,
                str(benchmark.reference),
            ]
        )
    if result.returncode == 0:
        return None
    lines = (result.stdout + result.stderr).strip().splitlines()
    return "fpcmp: " + (lines[0][:150] if lines else "output differs from reference")


def siblings(cpu: int) -> list[int]:
    """The other hardware threads of `cpu`'s core."""
    path = Path(f"/sys/devices/system/cpu/cpu{cpu}/topology/thread_siblings_list")
    if not path.exists():
        return []
    return [
        other
        for other in parse_cpu_list(path.read_text(encoding="utf-8"))
        if other != cpu
    ]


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
    exes: list[Path],
    events: tuple[str, ...],
    pmu: str,
    cpu: int | None,
    repeat: int,
) -> list[tuple[list[dict[str, float]], float, bool]]:
    """For each of `exes`, the counters of `repeat` runs, the largest share
    of time that another hardware thread of the pinned core was busy during
    one of them, which slows the benchmark down, and whether that share is
    known: not if the measurement is not pinned, or if a run of a core with
    siblings was too short for /proc/stat to tell. Empty if perf counted
    nothing.

    The executables take turns, one run each per round, so that a slow
    phase of the machine falls on all of them alike rather than on the one
    measured during it. Each run is its own `perf stat`, so each gets the
    whole input; `perf stat -r` would share one stdin. perf writes its
    counts to a file of their own: a program's stderr that does not end in
    a newline (PolyBench's array dump) would run into the first of them."""
    names = [f"{pmu}/{event}/u" if pmu else f"{event}:u" for event in events]
    results: list[tuple[list[dict[str, float]], float, bool]] = [
        ([], 0.0, cpu is not None) for _ in exes
    ]
    with reserve_perf_core(cpu), tempfile.TemporaryDirectory() as scratch:
        counts = Path(scratch) / "perf.csv"
        prefix = [host_command("perf"), "stat", "-x", ",", "-o", str(counts)]
        prefix += ["-e", ",".join(names)]
        if cpu is not None:
            prefix += ["taskset", "-c", str(cpu)]
        others = siblings(cpu) if cpu is not None else []
        for _ in range(repeat):
            for index, exe in enumerate(exes):
                runs, disturbed, known = results[index]
                counts.unlink(missing_ok=True)
                before = cpu_ticks(others)
                run_with_input(
                    benchmark, [*prefix, str(exe), *benchmark.args], capture=False
                )
                after = cpu_ticks(others)
                # /proc/stat counts 10 ms ticks: a run shorter than a few of
                # them says nothing either way.
                if after[1] - before[1] >= MIN_TICKS * max(len(others), 1):
                    share = (after[0] - before[0]) / (after[1] - before[1])
                    disturbed = max(disturbed, share)
                elif others:
                    known = False
                output = counts.read_text() if counts.exists() else ""
                counters = parse_perf(output, events, names)
                if not counters:
                    return []
                runs.append(counters)
                results[index] = (runs, disturbed, known)
    return results


CALLGRIND_HELPER = ROOT / "scripts" / "bench_callgrind.ll"
CALLGRIND_OPTIONS = [
    "--tool=callgrind",
    "--dump-instr=yes",
    "--collect-jumps=yes",
    "--trace-children=yes",
    "--separate-threads=no",
    "--skip-plt=no",
]
# The function listing collect_bolt() reads goes to stdout; the profile
# counts every edge of a function's spanning tree, which the runtime
# completes to all edges when it writes the profile.
BOLT_OPTIONS = [
    "-instrument",
    "--instrumentation-file-append-pid",
    "-print-cfg",
    "-print-dyno-stats-only",
]
# crt's helpers, which end in an indirect tail call BOLT rejects in every
# program; the console omits them from the functions BOLT did not count.
BOLT_UNCOVERED_CRT = frozenset(["register_tm_clones", "deregister_tm_clones"])
# Public libc exec entry points, without matching unrelated application or
# loader functions containing "exec". Each snapshot zeroes counters afterward.
EXEC_FUNCTIONS = (
    "execve",
    "execveat",
    "fexecve",
    "execv",
    "execvp",
    "execvpe",
    "execl",
    "execlp",
    "execle",
    "__execve",
    "__execvpe",
)


def profile_metadata(path: Path) -> dict[str, Any]:
    """A raw profile's image, PID and Ir; summaries exclude call associations."""
    metadata: dict[str, Any] = {"file": path.name}
    events = ["Ir"]
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        key, _, value = line.partition(":")
        if key == "events":
            events = value.split()
        elif key in ("pid", "cmd"):
            metadata["command" if key == "cmd" else key] = value.strip()
        elif key == "desc" and value.strip().startswith("Trigger:"):
            metadata["trigger"] = value.strip()
        elif key == "summary" and "Ir" in events:
            metadata["Ir"] = int(value.split()[events.index("Ir")])
    if "Ir" not in metadata:
        raise RuntimeError(f"callgrind: no Ir summary in {path.name}")
    return metadata


def profile_files(profile: Path, *, inherited: bool = False) -> list[Path]:
    """A raw profile, or all disjoint segments of a cached process manifest."""
    profile = profile.resolve()
    if profile.read_text(encoding="utf-8", errors="replace").startswith("{"):
        manifest = json.loads(profile.read_text(encoding="utf-8"))
        return [
            profile.parent / part["file"]
            for part in manifest["profiles"]
            if inherited or "inherited_Ir" not in part
        ]
    return [profile]


def profile_identity(profile: Path) -> list[str]:
    return [
        file_hash(profile),
        *(file_hash(part) for part in profile_files(profile, inherited=True)),
    ]


def build_callgrind_helper(out: Path) -> Path:
    """Build only for a process run; timing and single-process runs never load it."""
    helper = out.parent / "fork-helper.so"
    result = subprocess.run(
        [  # noqa: S607 - use the same clang found for suite compilation
            "clang",
            "-shared",
            "-fPIC",
            "-O2",
            "-Wno-unused-command-line-argument",
            str(CALLGRIND_HELPER),
            "-o",
            str(helper),
        ],
        capture_output=True,
        text=True,
        env=CLANG_ENV,
        timeout=COMPILE_TIMEOUT,
    )
    if result.returncode:
        raise RuntimeError(f"callgrind helper: {result.stderr[-300:]}")
    return helper


def collect_callgrind(
    benchmark: Benchmark,
    exe: Path,
    directory: Path,
    expected_returncode: int,
    helper: Path | None = None,
) -> tuple[list[Path], str]:
    directory.mkdir()
    pattern = str(directory / "profile.%p")
    options = list(CALLGRIND_OPTIONS)
    env = None
    if helper is not None:
        pattern += ".%q{LLPARSE_CALLGRIND_IMAGE}"
        options += [f"--dump-before={name}" for name in EXEC_FUNCTIONS]
        env = execution_environment(benchmark)
        env["LD_PRELOAD"] = str(helper) + (
            ":" + env["LD_PRELOAD"] if env.get("LD_PRELOAD") else ""
        )
        env["LLPARSE_CALLGRIND_IMAGE"] = "0"
    command = [
        "valgrind",
        *options,
        f"--callgrind-out-file={pattern}",
        str(exe),
        *benchmark.args,
    ]
    if env is None:
        result = run_with_input(benchmark, command, False, CALLGRIND_TIMEOUT)
    else:
        result = run_with_input(benchmark, command, False, CALLGRIND_TIMEOUT, env=env)
    if (
        result.returncode < 0
        or result.returncode != expected_returncode
        or "Unrecognised instruction" in result.stderr
        or "Bad option:" in result.stderr
    ):
        lines = result.stderr.strip().splitlines() or ["no diagnostic"]
        diagnostic = next(
            (line for line in lines if "Unrecognised instruction" in line), lines[-1]
        )
        raise RuntimeError(
            f"callgrind exited {result.returncode}, expected {expected_returncode}: "
            f"{diagnostic[:150]}"
        )
    # Valgrind opens a final-output placeholder at image startup. An exec
    # leaves that file empty; numbered pre-exec dumps contain its counters.
    profiles = sorted(p for p in directory.glob("profile.*") if p.stat().st_size)
    if not profiles:
        raise RuntimeError("callgrind: no profile written")
    if "--collect-jumps=yes" in options:
        for profile in profiles:
            with profile.open("a", encoding="utf-8") as file:
                file.write("\ndesc: bench.collect-jumps=yes\n")
    return profiles, result.stderr


def callgrind(
    benchmark: Benchmark,
    exe: Path,
    out: Path | None = None,
    expected_returncode: int = 0,
) -> float:
    """Collect every process/image, without inherited pre-fork counter copies.

    A single-process run retains its raw profile and old Ir definition. A
    process run writes a manifest of disjoint profile segments instead.
    """
    out = out or exe.with_name(exe.name + ".callgrind")
    out.unlink(missing_ok=True)
    profiles: list[Path] = []
    diagnostic = ""
    if not benchmark.profile_processes:
        with tempfile.TemporaryDirectory(dir=out.parent) as scratch:
            profiles, diagnostic = collect_callgrind(
                benchmark, exe, Path(scratch) / "probe", expected_returncode
            )
            if (
                len(profiles) == 1
                and len(re.findall(r"^==\d+== Command:", diagnostic, re.MULTILINE)) <= 1
            ):
                count = profile_metadata(profiles[0])["Ir"]
                shutil.copyfile(profiles[0], out)
                return float(count)
        print(
            f"  {benchmark.name}: fork/exec detected; retrying with process profiles",
            file=sys.stderr,
        )
    helper = build_callgrind_helper(out)
    directory = out.parent / (out.name + ".profiles")
    if directory.exists():
        shutil.rmtree(directory)
    profiles, diagnostic = collect_callgrind(
        benchmark, exe, directory, expected_returncode, helper
    )
    parts = []
    for profile in profiles:
        part = profile_metadata(profile)
        part["file"] = str(profile.relative_to(out.parent))
        part["image"] = profile.name.split(".")[2]
        if "llparse-fork-prefix" in part.get("trigger", ""):
            part["inherited_Ir"], part["Ir"] = part["Ir"], 0
        parts.append(part)
    announced = re.findall(r"^==(\d+)== Command:", diagnostic, re.MULTILINE)
    root_pid = announced[0] if announced else None
    reset = {part["pid"] for part in parts if "inherited_Ir" in part}
    # An exec announces the child's PID too. That announcement proves no
    # fork reset: require its snapshot even when the child subsequently execs.
    if any(part["pid"] != root_pid and part["pid"] not in reset for part in parts):
        raise RuntimeError(
            "callgrind: fork bypassed pthread_atfork; refusing inherited counts"
        )
    count = sum(part["Ir"] for part in parts)
    out.write_text(
        json.dumps(
            {"format": 1, "executable": str(exe), "Ir": count, "profiles": parts},
            indent=1,
        ),
        encoding="utf-8",
    )
    return float(count)


def callgrind_position(text: str, previous: int) -> int:
    """Decode a compressed instruction address or source line position."""
    if text == "*":
        return previous
    if text.startswith(("+", "-")):
        return previous + int(text, 16 if "0x" in text else 10)
    return int(text, 16 if text.startswith("0x") else 10)


@dataclass(slots=True)
class InstructionCost:
    count: int = 0
    taken: int | None = None
    fallthrough: int | None = None
    jumps_collected: bool = False
    calls: int = 0

    def add(self, other: InstructionCost) -> None:
        self.jumps_collected &= other.jumps_collected
        self.count += other.count
        self.calls += other.calls
        if other.taken is not None:
            self.taken = (self.taken or 0) + other.taken
            self.fallthrough = (self.fallthrough or 0) + (other.fallthrough or 0)


def callgrind_instruction_counts(
    profile: Path, exe: Path, object_name: str | None = None
) -> dict[int, int]:
    return {
        address: cost.count
        for address, cost in callgrind_instruction_data(
            profile, exe, object_name
        ).items()
    }


def recover_callgrind_image_rows(
    exe: Path,
    main: dict[int, InstructionCost],
    unknown: dict[int, InstructionCost],
    targets: dict[int, set[int]],
    jumps_collected: bool,
) -> None:
    """Recover unnamed ELF sections using a proven PLT call target/load bias.

    Callgrind names .text costs by ELF-relative address but assigns stripped
    init/fini/PLT code to ??? at runtime addresses. Direct calls to named PLT
    entries establish the relocation without assuming Valgrind's mapping base.
    Non-PIE ET_EXEC images have fixed virtual addresses, including segments
    with no executed PLT calls. Legacy PLT propagation retains its old scope.
    """
    if not unknown or not exe.is_file():
        return
    with exe.open("rb") as file:
        header = file.read(18)
    fixed_addresses = header[:6] == b"\x7fELF\x02\x01" and header[16:18] == b"\x02\x00"
    if not targets and not fixed_addresses:
        return
    output = run(["objdump", "-d", "--no-show-raw-insn", str(exe)])
    if output.returncode:
        raise RuntimeError(f"objdump: {output.stderr.strip()[-200:]}")
    rows = list(asm_summary.objdump_rows(output.stdout))
    biases = {0} if fixed_addresses else set()
    for row in rows:
        if row.mnemonic not in ("call", "callq"):
            continue
        match = re.match(r"([0-9a-fA-F]+) <[^>]*@plt", row.operands)
        cost = main.get(row.address)
        if match is None or cost is None or not cost.calls:
            continue
        if cost.count != cost.calls:
            return  # Legacy PLT cost propagation: retain the original scope.
        destination = int(match[1], 16)
        for target in targets.get(row.address, ()):
            if target in unknown and (target - destination) % 4096 == 0:
                biases.add(target - destination)
    if len(biases) != 1:
        return  # No unambiguous mapping evidence: never guess an image base.
    bias = biases.pop()
    addresses = {row.address for row in rows}
    for address, cost in unknown.items():
        relocated = address - bias
        if relocated in addresses:
            cost.jumps_collected = jumps_collected
            main.setdefault(relocated, InstructionCost(jumps_collected=True)).add(cost)


def callgrind_instruction_data(
    profile: Path, exe: Path, object_name: str | None = None
) -> dict[int, InstructionCost]:
    """Read exclusive Ir costs for the executable, excluding shared objects.

    Decode object names and relative positions from the Callgrind format.
    jcnd=taken/executed target (Valgrind) and jcnd=executed taken target
    (manual) attach branch counts to the FOLLOWING source-position row.
    jump/calls associations also advance source positions but add no Ir.
    Call association rows contain callee costs, so only their positions
    update the decoding state. The profile's command identifies the original
    executable when a cached profile is reused for another configuration.
    See https://valgrind.org/docs/manual/cl-format.html.
    """
    if profile.resolve().read_text(encoding="utf-8", errors="replace").startswith("{"):
        manifest = json.loads(profile.resolve().read_text(encoding="utf-8"))
        combined: dict[int, InstructionCost] = {}
        for part in profile_files(profile):
            for address, count in callgrind_instruction_data(
                part, exe, manifest["executable"]
            ).items():
                combined.setdefault(address, InstructionCost(jumps_collected=True)).add(
                    count
                )
        return combined
    objects: dict[str, str] = {}
    counts: dict[str, dict[int, InstructionCost]] = {}
    targets: dict[str, dict[int, set[int]]] = {}
    current_object = ""
    command = ""
    positions = ["line"]
    previous = [0]
    events: list[str] = []
    association = False
    calls = 0
    call_target: int | None = None
    branch: tuple[int, int] | None = None
    jumps_collected = False
    with profile.open(encoding="utf-8", errors="replace") as file:
        for raw in file:
            line = raw.strip()
            if line == "desc: bench.collect-jumps=yes":
                jumps_collected = True
            elif line.startswith("cmd:"):
                command = line.removeprefix("cmd:").strip()
            elif line.startswith("positions:"):
                positions = line.removeprefix("positions:").split()
                previous = [0] * len(positions)
            elif line.startswith("events:"):
                events = line.removeprefix("events:").split()
            elif line.startswith(("ob=", "cob=")):
                kind, name = line.split("=", 1)
                match = re.fullmatch(r"\((\d+)\)(?:\s+(.*))?", name)
                if match:
                    identifier, definition = match.groups()
                    if definition is not None:
                        objects[identifier] = definition
                    name = objects[identifier]
                if kind == "ob":
                    current_object = name
            elif line.startswith(("calls=", "jump=")):
                association = True
                if line.startswith("calls="):
                    fields = line.removeprefix("calls=").split()
                    calls = int(fields[0])
                    if "instr" in positions:
                        index = positions.index("instr")
                        call_target = callgrind_position(
                            fields[1 + index], previous[index]
                        )
            elif line.startswith("jcnd="):
                fields = line.removeprefix("jcnd=").split()
                if "/" in fields[0]:
                    taken, executed = map(int, fields[0].split("/"))
                else:
                    # The documented spelling is executed, taken, target.
                    executed, taken = map(int, fields[:2])
                if not 0 <= taken <= executed:
                    raise RuntimeError(f"invalid conditional jump counts: {line}")
                branch = (taken, executed - taken)
                association = True
            elif line and line[0] in "0123456789*+-":
                fields = line.split()
                previous = list(
                    starmap(
                        callgrind_position,
                        zip(fields[: len(positions)], previous, strict=True),
                    )
                )
                if "instr" in positions and "Ir" in events:
                    address = previous[positions.index("instr")]
                    by_address = counts.setdefault(current_object, {})
                    if call_target is not None:
                        targets.setdefault(current_object, {}).setdefault(
                            address, set()
                        ).add(call_target)
                    if calls:
                        by_address.setdefault(address, InstructionCost()).calls += calls
                    if branch is not None:
                        by_address.setdefault(address, InstructionCost()).add(
                            InstructionCost(0, *branch)
                        )
                    elif not association:
                        index = len(positions) + events.index("Ir")
                        cost = int(fields[index]) if index < len(fields) else 0
                        by_address.setdefault(address, InstructionCost()).count += cost
                association = False
                calls = 0
                call_target = None
                branch = None
    if "instr" not in positions or "Ir" not in events:
        raise RuntimeError("callgrind profile lacks instruction positions or Ir counts")
    for name, by_address in counts.items():
        if (
            name == object_name
            if object_name is not None
            else name == str(exe) or command == name or command.startswith(name + " ")
        ):
            for cost in by_address.values():
                cost.jumps_collected = jumps_collected
            recover_callgrind_image_rows(
                exe,
                by_address,
                counts.get("???", {}),
                targets.get(name, {}),
                jumps_collected,
            )
            return by_address
    if object_name is not None:
        return {}  # An exec helper image has none of the benchmark executable.
    raise RuntimeError("callgrind profile has no instruction counts for the executable")


def write_callgrind_disassembly(profile: Path, exe: Path, out: Path) -> None:
    """Annotate every instruction in objdump's executable disassembly with Ir."""
    counts = {
        address: cost.count
        for address, cost in profile_instruction_data(profile, exe).items()
    }
    result = run(["objdump", "-d", "--no-show-raw-insn", str(exe)])
    if result.returncode:
        raise RuntimeError(f"objdump: {result.stderr.strip()[-200:]}")
    width = max(2, len(f"{max(counts.values(), default=0):,}"))
    lines = [
        "# Ir: exclusive executed instruction counts; 0 means no recorded executions.",
        "# Executable sections only; shared-library costs remain in the raw profile.",
    ]
    for line in result.stdout.splitlines():
        match = re.match(r"^\s*([0-9a-fA-F]+):\s+\S", line)
        if match:
            count = counts.get(int(match[1], 16), 0)
            lines.append(f"{count:>{width},}  {line}")
        else:
            # Avoid embedding a configuration-specific path in a reusable report.
            if "file format" in line:
                line = "executable:     file format" + line.partition("file format")[2]
            lines.append(" " * (width + 2) + line)
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")


def cached_callgrind_disassembly(
    profile: Path, exe: Path, build: Path, out: Path
) -> Path:
    """Derive disassembly from existing profiles without repeating
    execution, as `out` in the run's directory."""
    key = {
        "profile": profile_identity(profile),
        "executable": executable_identity(exe),
        "tool": tool_version("objdump"),
        "harness": code_identity(write_callgrind_disassembly),
    }
    store = ArtifactStore(build)
    with store.file("asm", key, pin=out) as (path, reused):
        if not reused:
            write_callgrind_disassembly(profile, exe, path)
    return out


def _harness_file(path: Path, exe: Path, build: Path) -> bool:
    """Whether `path` is bench.py's: in the state, or `exe` or one of the
    `PROGRAM.*` files and directories next to it."""
    return path.resolve().is_relative_to(build.resolve()) or (
        path.parent.resolve() == exe.parent.resolve()
        and (path.name == exe.name or path.name.startswith(exe.name + "."))
    )


def runtime_key(benchmark: Benchmark, exe: Path, build: Path) -> dict[str, object]:
    """Include data files a benchmark can open as well as its stdin; not the
    executable and what bench.py leaves next to it (`PROGRAM.*`), nor the
    state."""
    directory = benchmark.run_directory.resolve()
    files = []
    for parent, directories, names in (
        () if benchmark.runtime_files is not None else directory.walk()
    ):
        directories[:] = sorted(
            name
            for name in directories
            if name != ".git" and not _harness_file(parent / name, exe, build)
        )
        for name in sorted(names):
            path = parent / name
            if path.is_file() and not _harness_file(path, exe, build):
                files.append((str(path.relative_to(directory)), file_hash(path)))
    environment = execution_environment(benchmark)
    if benchmark.external_build is not None and benchmark.runtime_origin:
        environment.update(
            (
                key,
                remap_external_word(value, {str(directory): benchmark.runtime_origin}),
            )
            for key, value in benchmark.environment
        )
    return {
        "executable": executable_identity(exe),
        **(
            {"external_build": str(benchmark.external_build)}
            if benchmark.external_build is not None
            else {}
        ),
        "args": tuple(
            remap_external_word(w, {str(directory): benchmark.runtime_origin})
            for w in benchmark.args
        )
        if benchmark.external_build is not None and benchmark.runtime_origin
        else benchmark.args,
        "stdin": file_hash(benchmark.stdin)
        if benchmark.stdin and not benchmark.numbers
        else hashlib.sha256(
            _input_text(benchmark).encode("utf-8", errors="surrogateescape")
        ).hexdigest(),
        "stdin_kind": "file" if benchmark.stdin and not benchmark.numbers else "pipe",
        # The program runs in a copy of the directory of the same name; its
        # files are named here, wherever the source or the state is.
        "directory": Path(benchmark.runtime_origin or directory).name,
        "files": benchmark.runtime_files
        if benchmark.runtime_files is not None
        else files,
        "environment_sha256": digest(environment),
    }


class PerfUnavailableError(RuntimeError):
    """A perf invocation produced no usable counters; never cache it."""


# The one-minute load average, before a measurement, up to which its
# samples may be used again: the benchmark measured just before adds up to
# one itself.
QUIET_LOAD = 2.0


def timing_machine(cpu: int | None) -> dict[str, str]:
    """Settings of the machine that change cycles without changing the CPU,
    kernel or host: the frequency governor and energy preference of `cpu`,
    turbo, SMT and address-space randomization."""
    core = f"/sys/devices/system/cpu/cpu{0 if cpu is None else cpu}/cpufreq"
    files = {
        "governor": f"{core}/scaling_governor",
        "energy_preference": f"{core}/energy_performance_preference",
        "no_turbo": "/sys/devices/system/cpu/intel_pstate/no_turbo",
        "boost": "/sys/devices/system/cpu/cpufreq/boost",
        "smt": "/sys/devices/system/cpu/smt/active",
        "aslr": "/proc/sys/kernel/randomize_va_space",
    }
    result = {}
    for name, path in files.items():
        try:
            result[name] = Path(path).read_text(encoding="utf-8").strip()
        except OSError:
            result[name] = ""
    return result


def load_average() -> float:
    """The one-minute load average of the machine."""
    return os.getloadavg()[0]


def reusable_measurement(measurement: dict[str, Any]) -> bool:
    """Whether samples may stand for a new measurement: taken pinned, on a
    quiet machine, and known undisturbed by the other thread of their core
    (doc/bench.md, "Cache keys")."""
    return (
        measurement.get("disturbance_known") is True
        and measurement["disturbed"] <= DISTURBED
        and measurement.get("load", math.inf) <= QUIET_LOAD
    )


def _reusable_perf(path: Path) -> bool:
    try:
        measurements = json.loads(path.read_text(encoding="utf-8"))["measurements"]
    except (OSError, ValueError, KeyError):
        return False
    return bool(measurements) and reusable_measurement(measurements[-1])


def perf_key(
    benchmark: Benchmark, exe: Path, args: argparse.Namespace, pmu: str, cpu: int | None
) -> dict[str, object]:
    """What a perf measurement of `exe` stands for: executable, inputs,
    protocol and machine. `order` names the protocol's interleaved runs:
    samples of the old one, every run of a program in one block, are not
    taken for them."""
    return {
        "runtime": runtime_key(benchmark, exe, args.build),
        "tool": host_tool_version("perf"),
        "cpu": cpu,
        "cpu_identity": cpu_identity(),
        "host": os.uname().nodename,
        "kernel": os.uname().release,
        "machine": timing_machine(cpu),
        "events": args.events,
        "pmu": pmu,
        "repeat": args.repeat,
        "order": "interleaved",
        "harness": code_identity(perf_stat),
    }


def _reusable_together(paths: list[Path]) -> bool:
    """Whether the latest measurements in the perf entries `paths` may all
    be reused, and, if there are several, were taken in one session."""
    sessions = set()
    for path in paths:
        if not _reusable_perf(path):
            return False
        latest = json.loads(path.read_text(encoding="utf-8"))["measurements"][-1]
        sessions.add(latest.get("session"))
    return len(paths) == 1 or (len(sessions) == 1 and None not in sessions)


def cached_perf(
    benchmark: Benchmark,
    exes: list[Path],
    args: argparse.Namespace,
    pmu: str,
    cpu: int | None,
) -> list[tuple[list[dict[str, float]], float]]:
    """Perf samples of each of `exes`, measured again unless the latest
    ones of the same executable, inputs, protocol and machine may be
    reused. Numbers that are compared were taken in turn: the samples are
    reused only if those of every distinct key may be and, with more than
    one key, were measured together (the same `session`); otherwise all are
    measured again, interleaved (perf_stat()). An entry keeps all
    measurements of its key, the latest last; executables of the same key
    share one."""
    store = ArtifactStore(args.build)
    keys = [perf_key(benchmark, exe, args, pmu, cpu) for exe in exes]
    first: dict[str, int] = {}
    for index, key in enumerate(keys):
        first.setdefault(json.dumps(key, sort_keys=True), index)
    distinct = list(first.values())
    refresh = args.remeasure_perf or not _reusable_together(
        [store.path("perf", keys[index]) for index in distinct]
    )
    with contextlib.ExitStack() as stack:
        entries = {
            index: stack.enter_context(
                store.file(
                    "perf",
                    keys[index],
                    pin=exes[index].with_name(exes[index].name + ".perf.json"),
                    refresh=refresh,
                    valid=_reusable_perf,
                )
            )
            for index in distinct
        }
        fresh = [index for index in distinct if not entries[index][1]]
        if fresh:
            # A cache hit needs no timing lock. Serialize fresh timing across
            # cores in this state too: shared caches and power budgets couple
            # them. Compilation/checks/profiling never take this lock.
            with file_lock(args.build / "perf.lock"):
                load = load_average()
                measured = perf_stat(
                    benchmark,
                    [exes[index] for index in fresh],
                    args.events,
                    pmu,
                    cpu,
                    args.repeat,
                )
            if not measured:
                raise PerfUnavailableError(
                    "perf stat reported nothing; is perf_event_paranoid <= 2?"
                )
            now = time.time_ns()
            session = uuid.uuid4().hex
            for index, (runs, disturbed, known) in zip(fresh, measured, strict=True):
                try:
                    history = json.loads(store.path("perf", keys[index]).read_text())
                except (OSError, ValueError):
                    history = {"measurements": []}
                history["measurements"].append(
                    {
                        "runs": runs,
                        "disturbed": disturbed,
                        "disturbance_known": known,
                        "load": load,
                        "measured_at_ns": now,
                        "session": session,
                    }
                )
                entries[index][0].write_text(json.dumps(history), encoding="utf-8")
        latest = {
            index: json.loads(entries[index][0].read_text(encoding="utf-8"))[
                "measurements"
            ][-1]
            for index in distinct
        }
    return [
        (
            latest[first[json.dumps(key, sort_keys=True)]]["runs"],
            latest[first[json.dumps(key, sort_keys=True)]]["disturbed"],
        )
        for key in keys
    ]


def dynamorio_environment(benchmark: Benchmark, config: Path) -> dict[str, str]:
    """What `benchmark` runs in under drrun, which registers the process in
    `config`: the benchmark's HOME is no directory. The path is the same
    for every configuration."""
    config.mkdir(parents=True, exist_ok=True)
    return {**execution_environment(benchmark), "DYNAMORIO_CONFIGDIR": str(config)}


def collect_dynamorio(
    benchmark: Benchmark,
    exe: Path,
    directory: Path,
    tools: dynamorio.Tools,
    expected_returncode: int,
    config: Path,
) -> float:
    """Run `exe` under DynamoRIO and leave its validated profile manifest,
    `profile.dynamorio`, and the segments it names in `directory`, with
    drrun's configuration directory `config`."""
    parts = directory / "segments"
    parts.mkdir()
    command = [
        str(tools.runner),
        *dynamorio.OPTIONS,
        "-c",
        str(tools.client),
        "--output",
        str(parts / "counts"),
        "--",
        str(exe),
        *benchmark.args,
    ]
    environment = dynamorio_environment(benchmark, config)
    result = run_with_input(
        benchmark, command, False, CALLGRIND_TIMEOUT, env=environment
    )
    dynamorio.check_rejections(parts)
    if (
        result.returncode < 0
        or result.returncode != expected_returncode
        or "instruction_counts:" in result.stderr
        or "DynamoRIO internal crash" in result.stderr
    ):
        raise RuntimeError(
            f"DynamoRIO exited {result.returncode}, "
            f"expected {expected_returncode}: "
            f"{result.stderr[-300:]}"
        )
    return dynamorio.manifest(parts, exe, directory / "profile.dynamorio", tools)


def cached_dynamorio(
    benchmark: Benchmark, exe: Path, build: Path, expected_returncode: int = 0
) -> float:
    """Collect a validated run with process manifests and the shared rows
    cache. The profile is unpacked next to `exe`, `PROGRAM.dynamorio.d`."""
    tools = dynamorio.setup(build)
    key = {
        "expected_exit": expected_returncode,
        "runtime": runtime_key(benchmark, exe, build),
        "tool": tools.identity(),
        "cpu_identity": cpu_identity(),
        # The vDSO the program runs is the kernel's.
        "kernel": os.uname().release,
        "harness": code_identity(collect_dynamorio),
    }
    store = ArtifactStore(build)
    for suffix in (".dynamorio", ".dynamorio.asm"):
        exe.with_name(exe.name + suffix).unlink(missing_ok=True)
    unpacked = exe.with_name(exe.name + ".dynamorio.d")
    with store.archive("dynamorio.tar", key, unpacked) as (directory, reused):
        if not reused:
            count = collect_dynamorio(
                benchmark,
                exe,
                directory,
                tools,
                expected_returncode,
                build / bench_cache.DYNAMORIO_CONFIG,
            )
            (directory / "results.json").write_text(json.dumps(count))
        count = float(json.loads((directory / "results.json").read_text()))
    profile = unpacked / "profile.dynamorio"
    symlink(profile, exe.with_name(exe.name + ".dynamorio"))
    cached_callgrind_disassembly(
        profile, exe, build, exe.with_name(exe.name + ".dynamorio.asm")
    )
    return count


def profile_instruction_data(profile: Path, exe: Path) -> dict[int, InstructionCost]:
    """One address-cost interface for both profilers and all downstream reports."""
    with profile.open(encoding="utf-8", errors="replace") as file:
        first = file.read(1)
    if (
        first == "{"
        and json.loads(profile.read_text(encoding="utf-8")).get("profiler")
        == "dynamorio"
    ):
        return {
            address: InstructionCost(count, taken, fall, True)
            for address, (count, taken, fall) in dynamorio.instruction_data(
                profile, exe
            ).items()
        }
    return callgrind_instruction_data(profile, exe)


def cached_callgrind(
    benchmark: Benchmark, exe: Path, build: Path, expected_returncode: int = 0
) -> float:
    # Older entries may contain a summary written on a fatal signal. A key
    # recording the validated exit excludes those unverified measurements.
    for suffix in (".callgrind", ".callgrind.asm"):
        exe.with_name(exe.name + suffix).unlink(missing_ok=True)
    key = {
        "expected_exit": expected_returncode,
        "runtime": runtime_key(benchmark, exe, build),
        "tool": tool_version("valgrind"),
        "options": CALLGRIND_OPTIONS,
        "process_format": 2,
        "jump_format": 1,
        "process_hint": benchmark.profile_processes,
        "helper": file_hash(CALLGRIND_HELPER),
        "helper_compiler": tool_version("clang"),
        "cpu_identity": cpu_identity(),
        "kernel": os.uname().release,
        "harness": code_identity(callgrind),
    }
    store = ArtifactStore(build)
    unpacked = exe.with_name(exe.name + ".callgrind.d")
    with store.archive("callgrind.tar", key, unpacked) as (directory, reused):
        if not reused:
            count = callgrind(
                benchmark, exe, directory / "profile.callgrind", expected_returncode
            )
            (directory / "results.json").write_text(json.dumps(count))
        count = float(json.loads((directory / "results.json").read_text()))
    profile = unpacked / "profile.callgrind"
    symlink(profile, exe.with_name(exe.name + ".callgrind"))
    cached_callgrind_disassembly(
        profile, exe, build, exe.with_name(exe.name + ".callgrind.asm")
    )
    return count


def bolt_tool() -> str:
    """llvm-bolt from LLVM_BOLT, else from the flake's bolt, or with
    --host-path from PATH."""
    if bolt := os.environ.get("LLVM_BOLT"):
        return bolt
    if TOOL_PATH["bolt"]:
        return str(Path(TOOL_PATH["bolt"]) / "llvm-bolt")
    return "llvm-bolt"


def loaded_identity(path: Path) -> str:
    """The sections the loader maps, with their addresses: what runs, without
    the symbol table that `--emit-relocs` extends."""
    return executable_identity(path, symbols=False)


def collect_bolt(
    benchmark: Benchmark,
    exe: Path,
    relocs: Path,
    directory: Path,
    expected_returncode: int,
) -> None:
    """Instrument `relocs` with BOLT, run it, and leave its function listing
    and fdata profile in `directory`.

    The instrumented program writes its profile to a path fixed when BOLT
    rewrites it, one file per process; it lives only for this run, next to
    `exe`, under `exe`'s name. A program that forks or execs is refused: a
    forked child writes the counts of its parent before the fork again, and
    an exec loses those of the replaced image."""
    if loaded_identity(relocs) != loaded_identity(exe):
        raise RuntimeError("BOLT: linking with relocations changed the program")
    profiles = directory / "profiles"
    profiles.mkdir()
    instrumented = exe.with_name(exe.name + ".bolt") / exe.name
    instrumented.parent.mkdir(exist_ok=True)
    rewritten = run(
        [
            bolt_tool(),
            str(relocs),
            "-o",
            str(instrumented),
            f"--instrumentation-file={profiles / 'profile'}",
            *BOLT_OPTIONS,
        ]
    )
    if rewritten.returncode:
        raise RuntimeError(f"llvm-bolt: {rewritten.stderr.strip()[-200:]}")
    (directory / "functions.txt").write_text(rewritten.stdout, encoding="utf-8")
    try:
        result = run_with_input(
            benchmark, [str(instrumented), *benchmark.args], False, CALLGRIND_TIMEOUT
        )
    finally:
        shutil.rmtree(instrumented.parent)
    if result.returncode != expected_returncode:
        raise RuntimeError(
            f"BOLT-instrumented program exited {result.returncode}, expected "
            f"{expected_returncode}: {result.stderr.strip()[-150:]}"
        )
    written = sorted(profiles.iterdir())
    if len(written) != 1:
        raise RuntimeError(
            f"BOLT: {len(written)} profiles written; fork and exec are not supported"
        )
    written[0].rename(directory / "profile.fdata")
    profiles.rmdir()


def cached_bolt(
    benchmark: Benchmark,
    exe: Path,
    asms: list[Path],
    build: Path,
    expected_returncode: int = 0,
    *,
    gcc: bool = False,
) -> tuple[float, dict[str, int]]:
    """The executable's instructions run under BOLT's instrumentation, and the
    functions BOLT left uncounted with their entry counts. Leaves
    `PROGRAM.bolt.fdata` and `PROGRAM.instructions.csv` next to `exe`.
    `gcc` says that gcc made `asms` (link())."""
    exe.with_name(exe.name + ".bolt.fdata").unlink(missing_ok=True)
    key = {
        "expected_exit": expected_returncode,
        "runtime": runtime_key(benchmark, exe, build),
        "tool": tool_version(bolt_tool()),
        "options": BOLT_OPTIONS,
        "linker": tool_version(compiler(benchmark)),
        "cpu_identity": cpu_identity(),
        "kernel": os.uname().release,
        "harness": code_identity(collect_bolt, bolt_rows),
    }
    store = ArtifactStore(build)
    unpacked = exe.with_name(exe.name + ".bolt.d")
    with store.archive("bolt.tar", key, unpacked) as (directory, reused):
        if not reused:
            relocs = link(benchmark, asms, relocations=True, gcc=gcc, state=build)
            collect_bolt(benchmark, exe, relocs, directory, expected_returncode)
            bolt_rows(exe, directory)
        count, uncovered = json.loads((directory / "results.json").read_text())
    symlink(unpacked / "profile.fdata", exe.with_name(exe.name + ".bolt.fdata"))
    symlink(
        unpacked / "instructions.csv", exe.with_name(exe.name + ".instructions.csv")
    )
    return float(count), uncovered


def bolt_rows(exe: Path, directory: Path) -> None:
    """The instruction rows and counts of a BOLT profile in `directory`."""
    instructions = objdump_instructions(exe)
    profile = bolt_profile.read_profile(
        (directory / "functions.txt").read_text(encoding="utf-8"),
        (directory / "profile.fdata").read_text(encoding="utf-8"),
        instructions,
    )
    counts = {
        address: InstructionCost(
            count, *profile.branches.get(address, (None, None)), True
        )
        for address, count in profile.counts.items()
    }
    with (directory / "instructions.csv").open(
        "w", encoding="utf-8", newline=""
    ) as file:
        csv.writer(file).writerows(counted_rows(instructions, counts))
    (directory / "results.json").write_text(
        json.dumps([sum(profile.counts.values()), profile.uncovered])
    )


# Instruction prefixes objdump prints as separate words before a mnemonic;
# the instruction database records them apart from it.
INSTRUCTION_DB_SCHEMA = """
create table if not exists runs(
    run integer primary key, started timestamp, command varchar, cpu varchar,
    march varchar);
create table if not exists programs(
    program integer primary key, run integer, benchmark varchar, config varchar,
    kind varchar, compiler varchar, executable_sha256 varchar,
    ir_sha256 varchar);
create table if not exists instructions(
    program integer, function varchar, address ubigint, count ubigint,
    prefixes varchar, mnemonic varchar, operands varchar, normalized varchar);
create or replace view latest_programs as
    select * from programs
    qualify row_number() over (partition by benchmark, config order by run desc)
        = 1;
"""


InstructionRow = tuple[str, int, int, str, str, str, str, int | None, int | None, int]


def objdump_instructions(exe: Path) -> list[asm_summary.Instruction]:
    """`exe`'s instructions with their sizes: 15 bytes, the longest an x86
    instruction can be, keep every encoding on its instruction's line."""
    result = run(["objdump", "-d", "--insn-width=15", str(exe)])
    if result.returncode:
        raise RuntimeError(f"objdump: {result.stderr.strip()[-200:]}")
    return asm_summary.objdump_rows(result.stdout)


def instruction_rows(profile: Path, exe: Path) -> list[InstructionRow]:
    """AT&T executable instructions, exclusive Ir, and optional branch counts."""
    return counted_rows(
        objdump_instructions(exe), profile_instruction_data(profile, exe)
    )


def counted_rows(
    instructions: list[asm_summary.Instruction], counts: dict[int, InstructionCost]
) -> list[InstructionRow]:
    """The instruction database's rows of `instructions` with `counts`."""
    rows = []
    for row in instructions:
        cost = counts.get(row.address, InstructionCost())
        taken, fallthrough = cost.taken, cost.fallthrough
        if asm_summary.is_conditional(row.mnemonic) and cost.jumps_collected:
            # Valgrind dump.c omits zero-followed arcs, including contexts
            # of an address whose other contexts do have jcnd associations.
            # Cross-function conditional tail jumps are recorded as calls,
            # not jcnd arcs. Only conditional source instructions use these.
            taken = (taken or 0) + cost.calls
            fallthrough = cost.count - taken
        rows.append(
            (
                row.function,
                row.address,
                cost.count,
                row.prefixes,
                row.mnemonic,
                row.operands,
                normalize_mnemonic(row.mnemonic),
                taken,
                fallthrough,
                row.size,
            )
        )
    return rows


def cached_instruction_rows(
    profile: Path, exe: Path, build: Path, out: Path | None = None
) -> Path:
    """`instruction_rows()` as a CSV file in the store, without a header,
    linked as `out`, by default `PROGRAM.instructions.csv` next to `exe`."""
    key = {
        "profile": profile_identity(profile),
        "executable": executable_identity(exe),
        "tool": tool_version("objdump"),
        "harness": code_identity(instruction_rows),
    }
    out = out or exe.with_name(exe.name + ".instructions.csv")
    store = ArtifactStore(build)
    with store.file("csv", key, pin=out) as (path, reused):
        if not reused:
            with path.open("w", encoding="utf-8", newline="") as file:
                csv.writer(file).writerows(instruction_rows(profile, exe))
    return out


def import_duckdb() -> Any:
    """The duckdb module, which only --instruction-db needs."""
    try:
        return importlib.import_module("duckdb")
    except ImportError:
        fail(
            "--instruction-db needs duckdb; run with `uv run --group bench "
            "scripts/bench.py ...` or install the `bench` dependency group"
        )


@dataclass(slots=True)
class ProfiledProgram:
    """A program with its selected profile, for the instruction database."""

    benchmark: str
    config: Config
    exe: Path
    rows: Path
    profiler: str


def write_instruction_db(
    path: Path,
    programs: list[ProfiledProgram],
    command: str,
    cpu: int | None,
    march: str,
    ir_hashes: dict[str, str],
) -> None:
    """Append one run with its programs and their instructions to the
    DuckDB database at `path`."""
    with file_lock(path.with_suffix(path.suffix + ".lock")):
        _write_instruction_db(path, programs, command, cpu, march, ir_hashes)


def _write_instruction_db(
    path: Path,
    programs: list[ProfiledProgram],
    command: str,
    cpu: int | None,
    march: str,
    ir_hashes: dict[str, str],
) -> None:
    duckdb = import_duckdb()
    path.parent.mkdir(parents=True, exist_ok=True)
    with duckdb.connect(str(path)) as connection:
        connection.execute(INSTRUCTION_DB_SCHEMA)
        # Preserve existing Intel rows and mark the syntax of new AT&T rows.
        columns = {
            row[1]
            for row in connection.execute(
                "pragma table_info('instructions')"
            ).fetchall()
        }
        for name, kind in (
            ("taken", "ubigint"),
            ("fallthrough", "ubigint"),
            ("syntax", "varchar default 'intel'"),
            ("size", "utinyint"),
        ):
            if name not in columns:
                connection.execute(f"alter table instructions add column {name} {kind}")
        program_columns = {
            row[1]
            for row in connection.execute("pragma table_info('programs')").fetchall()
        }
        if "profiler" not in program_columns:
            connection.execute(
                "alter table programs add column profiler varchar default 'callgrind'"
            )
        connection.execute("begin")
        run_id = connection.execute(
            "select coalesce(max(run), 0) + 1 from runs"
        ).fetchone()[0]
        connection.execute(
            "insert into runs values (?, current_timestamp, ?, ?, ?)",
            [run_id, command, "any" if cpu is None else str(cpu), march],
        )
        program_id = connection.execute(
            "select coalesce(max(program), 0) from programs"
        ).fetchone()[0]
        for program in programs:
            program_id += 1
            config = program.config
            if config.kind == "llpc":
                compiler = host_output(["git", "rev-parse", "HEAD"], config.root)
                if config.dirty:
                    compiler += f"+dirty:{config.source_sha256[:12]}"
                compiler += "".join(f" {arg}" for arg in config.args)
            elif config.kind == "gcc":
                compiler = gcc_version("gcc")["version"].splitlines()[0]
                compiler += "".join(f" {arg}" for arg in config.args)
            else:
                # llc's first line is "LLVM (http://llvm.org/):".
                lines = tool_version(config.kind)["version"].splitlines()
                compiler = next(
                    (line.strip() for line in lines if "version" in line), lines[0]
                )
            connection.execute(
                "insert into programs values (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                [
                    program_id,
                    run_id,
                    program.benchmark,
                    config.label,
                    config.kind,
                    compiler,
                    file_hash(program.exe),
                    ir_hashes.get(program.benchmark, ""),
                    program.profiler,
                ],
            )
            connection.execute(
                "insert into instructions by name select ? as program, *, "
                "'att' as syntax from read_csv(?, header = false, columns = "
                "{'function': 'varchar', 'address': 'ubigint', 'count': 'ubigint', "
                "'prefixes': 'varchar', 'mnemonic': 'varchar', "
                "'operands': 'varchar', 'normalized': 'varchar', "
                "'taken': 'ubigint', 'fallthrough': 'ubigint', "
                "'size': 'utinyint'})",
                [program_id, str(program.rows)],
            )
        connection.execute("commit")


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
    asms: list[Path],
    expected: str | None,
    args: argparse.Namespace,
) -> tuple[Result, str | None, list[Path]]:
    """Link and check `config`'s program; the result, its output and the
    executables to time, one per code position (none if it is not timed).
    time_results() times those of all configurations together."""
    result = Result(benchmark.name, config.label, static=static_counts(asms))
    gcc = config.kind == "gcc"
    exe = link(benchmark, asms, gcc=gcc, state=args.build)
    if getattr(args, "code_bytes", False):
        result.code_padding = getattr(args, "include_padding", False)
        result.code_size = object_code_sizes(
            benchmark,
            asms,
            exe,
            gcc=gcc,
            padding=result.code_padding,
            state=args.build,
        )
    output = execute(benchmark, exe)
    wrong = check_output(benchmark, output, expected)
    if wrong is not None:
        result.status = "WRONG"
        result.detail = wrong
        return result, output, []
    if args.no_run or not benchmark.timed or not args.events:
        return result, output, []
    offsets = (
        args.offsets
        if args.all_offsets or benchmark.layout_sensitive is not False
        else 1
    )
    hot = has_hot_section(asms)
    # The first translation unit's padding moves all the code after it.
    variants = [
        link(
            benchmark,
            [padded(asms[0], index * PAD_STEP, hot), *asms[1:]],
            gcc=gcc,
            state=args.build,
        )
        for index in range(offsets)
    ]
    return result, output, variants


def time_results(
    benchmark: Benchmark,
    pending: list[tuple[Result, list[Path]]],
    args: argparse.Namespace,
    pmu: str,
    cpu: int | None,
) -> None:
    """Time the code positions of every configuration of `benchmark`
    together, run by run in turn, and give each result its counters: per
    position the median of the repetitions, then the mean over positions."""
    exes = [exe for _result, variants in pending for exe in variants]
    if not exes:
        return
    try:
        measured = cached_perf(benchmark, exes, args, pmu, cpu)
    except PerfUnavailableError as error:
        for result, _variants in pending:
            result.status = "NOPERF"
            result.detail = str(error)
        return
    position = 0
    for result, variants in pending:
        samples: dict[str, list[float]] = {}
        for runs, disturbed in measured[position : position + len(variants)]:
            result.disturbed = max(result.disturbed, disturbed)
            # The median of the repetitions: now and then a run takes
            # several times the branch misses of the others, with the same
            # code.
            for event in runs[0]:
                values = sorted(
                    counters[event] for counters in runs if event in counters
                )
                samples.setdefault(event, []).append(values[len(values) // 2])
        position += len(variants)
        # The mean over code positions, which all count.
        for event, values in samples.items():
            result.counters[event] = sum(values) / len(values)
            result.spread[event] = (min(values), max(values))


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
    *,
    top: int = 10,
) -> None:
    """Tables of the timed benchmarks per event, then static counts of all,
    and the code sizes of --code-bytes with their `top` functions."""
    by = {(r.benchmark, r.config): r for r in results}
    benchmarks = list(dict.fromkeys(r.benchmark for r in results))
    timed = [b for b in benchmarks if b not in untimed]
    base = configs[0].label
    width = max(len(b) for b in benchmarks) + 2
    for event in events:
        measured = benchmarks if event == "Ir" else timed
        if not measured:
            continue
        how = (
            "/".join(sorted({r.profiler for r in results})) if event == "Ir" else "mean"
        )
        print(f"\n{event} ({how}; ratio to {base})")
        print(" " * width + "".join(f"{c.label:>20}" for c in configs))
        totals = dict.fromkeys((c.label for c in configs), 0.0)
        complete = True
        for name in measured:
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
                if r.disturbed > DISTURBED and event != "Ir":
                    text += "!"
                cells.append(f"{text:>20}")
            print(f"{name:<{width}}" + "".join(cells))
        if complete and len(measured) > 1:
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
            text = f"{s['insts']:,}/{s['jmp']:,}/{s['rsp']:,}" if s else "-"
            cells.append(f"{text:>20}")
        print(f"{name:<{width}}" + "".join(cells))
    for line in code_size_report(results, configs, top):
        print(line)
    note = disturbed_note(results)
    if note:
        print(f"\n! {note}")
    for r in results:
        if r.status != "ok":
            print(problem_line(r))


# --code-bytes metrics, as CodeSize fields and their names in the reports.
CODE_SIZE_METRICS = (
    ("insts", "static instructions"),
    ("bytes", "static bytes"),
    ("executed", "executed instructions"),
    ("executed_bytes", "executed bytes"),
)


def code_size_title(results: list[Result]) -> str:
    """The heading of the --code-bytes tables, which says whether they count
    alignment padding."""
    padding = any(r.code_padding for r in results if r.code_size)
    return f"code size {'with' if padding else 'without'} alignment padding"


def code_size_total(result: Result | None, metric: str) -> int | None:
    """`metric` summed over `result`'s functions; None without code sizes,
    or for an executed metric if the program was not profiled."""
    if result is None or not result.code_size:
        return None
    values = [getattr(size, metric) for size in result.code_size.values()]
    if any(value is None for value in values):
        return None
    return sum(values)


def _size_cell(value: int | None, base: int | None, ratio: bool) -> str:
    if value is None:
        return "-"
    text = f"{value:,}"
    if ratio and base:
        text += f" ({value / base:.3f})"
    return text


def code_size_report(
    results: list[Result], configs: list[Config], top: int
) -> list[str]:
    """Tables of --code-bytes: per metric the programs side by side with the
    ratio to the first configuration, then per program the `top` functions
    with the most executed bytes in the first one (static bytes if it ran
    unprofiled)."""
    by = {(r.benchmark, r.config): r for r in results}
    benchmarks = list(dict.fromkeys(r.benchmark for r in results if r.code_size))
    if not benchmarks:
        return []
    base = configs[0].label
    labels = [c.label for c in configs]
    profilers = sorted(
        {
            r.profiler
            for r in results
            if any(size.executed is not None for size in r.code_size.values())
        }
    )
    lines = [
        "",
        f"{code_size_title(results)} (executed: "
        f"{'/'.join(profilers) or 'not profiled'}; ratio to {base})",
    ]
    for metric, title in CODE_SIZE_METRICS:
        values = {
            (name, label): code_size_total(by.get((name, label)), metric)
            for name in benchmarks
            for label in labels
        }
        if all(value is None for value in values.values()):
            continue
        rows = [[title, *labels]]
        for name in benchmarks:
            rows.append(
                [
                    name,
                    *(
                        _size_cell(
                            values[name, label], values[name, base], label != base
                        )
                        for label in labels
                    ),
                ]
            )
        if len(benchmarks) > 1 and all(v is not None for v in values.values()):
            totals = {
                label: sum(values[name, label] or 0 for name in benchmarks)
                for label in labels
            }
            rows.append(
                [
                    "total",
                    *(
                        _size_cell(totals[label], totals[base], label != base)
                        for label in labels
                    ),
                ]
            )
        lines.append("")
        lines.extend(asm_summary.format_table(rows))
    for name in benchmarks if top else []:
        own = by.get((name, base))
        if own is None or not own.code_size:
            continue
        executed = code_size_total(own, "executed_bytes") is not None
        metric = "executed_bytes" if executed else "bytes"
        functions = sorted(
            own.code_size,
            key=lambda function: (
                -(getattr(own.code_size[function], metric)),
                function,
            ),
        )[:top]
        metrics = ("executed_bytes", "bytes") if executed else ("bytes",)
        rows = [
            [
                "function",
                *(
                    f"{'executed' if m == 'executed_bytes' else 'static'} {label}"
                    for m in metrics
                    for label in labels
                ),
            ]
        ]
        for function in functions:
            cells = [function]
            for m in metrics:
                base_value = getattr(own.code_size[function], m)
                for label in labels:
                    result = by.get((name, label))
                    size = result.code_size.get(function) if result else None
                    cells.append(
                        _size_cell(
                            getattr(size, m) if size else None,
                            base_value,
                            label != base,
                        )
                    )
            rows.append(cells)
        what = "executed bytes" if executed else "bytes"
        lines.append("")
        lines.append(f"{name}: the functions with the most {what} in {base}")
        lines.extend(asm_summary.format_table(rows))
    return lines


def disturbed_note(results: list[Result]) -> str | None:
    """The warning about runs a busy sibling hardware thread slowed down."""
    disturbed = [r for r in results if r.disturbed > DISTURBED]
    if not disturbed:
        return None
    return (
        f"{len(disturbed)} result(s) ran while another thread of the pinned core "
        f"was busy (up to {max(r.disturbed for r in disturbed):.0%} of a run): "
        "their cycles are too high. Rerun on a quiet machine, or pick a core "
        "with --cpu."
    )


def problem_line(result: Result) -> str:
    return f"{result.status}: {result.benchmark} [{result.config}] {result.detail}"


# --------------------------------------------------------------------- html

# Format only count columns; leave numeric data, scaling and ratios untouched.
HTML_COUNT_FORMAT = {"fnName": "integer", "options": {"locale": "en-US"}}


def _embed_bundle(bundle: dict[str, object], id: str) -> str:
    """A Pivoette bundle as a `<pivoette-table>` with its JSON as an inline
    child script, safe to splice into an HTML page, and above it a
    `<pivoette-editor>`: an Edit button that opens the panel and the
    table's own editing controls on demand."""
    text = json.dumps(bundle).replace("</", "<\\/")
    return (
        f'<pivoette-editor for="{id}"></pivoette-editor>\n'
        f'<pivoette-table id="{id}">\n'
        f'<script type="application/json">{text}</script>\n'
        "</pivoette-table>"
    )


# The suite of llvm-test-suite programs and of local .ll files in reports.
LLVM_SUITE = "llvm"
LOCAL_SUITE = "local"
# Where llvm-test-suite programs whose names have no directory of the suite
# in front are: those named by their path under SingleSource/Benchmarks.
LLVM_SUITE_TOPS = ("SingleSource/", "MultiSource/", "Bitcode/", "MicroBenchmarks/")


def benchmark_suites(
    benchmarks: list[str], external: Collection[str]
) -> dict[str, tuple[str, str]]:
    """The suite of each benchmark and its name in that suite, as reports
    show them: an external suite's own name and the test's path in its
    build, LLVM_SUITE and the path in llvm-test-suite
    (`SingleSource/Benchmarks/Misc/pi`), or LOCAL_SUITE and the file's
    stem."""
    result = {}
    for name in benchmarks:
        prefix, _, rest = name.partition("/")
        if prefix in external and rest:
            result[name] = (prefix, rest)
        elif not rest:
            result[name] = (LOCAL_SUITE, name)
        elif name.startswith(LLVM_SUITE_TOPS):
            result[name] = (LLVM_SUITE, name)
        else:
            result[name] = (LLVM_SUITE, f"SingleSource/Benchmarks/{name}")
    return result


def pivoette_source(where: str) -> str:
    """The Pivoette element library, from a URL or a file, to put into a
    page."""
    try:
        if re.match(r"https?://", where):
            # Only http and https, by the match above.
            with urllib.request.urlopen(where, timeout=60) as response:  # noqa: S310
                return response.read().decode("utf-8")
        return Path(where).expanduser().read_text(encoding="utf-8")
    except (OSError, ValueError) as error:
        fail(f"cannot read the Pivoette library {where}: {error}")


# Hands the viewer's explicit theme, `data-theme` on the root element (as
# the claude.ai artifact viewer sets it), to the Pivoette elements, which
# otherwise follow only the system setting.
THEME_SCRIPT = (
    "(()=>{const root=document.documentElement;const apply=()=>{"
    "const theme=root.dataset.theme;"
    "for(const e of document.querySelectorAll('pivoette-table,pivoette-editor'))"
    "theme?e.setAttribute('theme',theme):e.removeAttribute('theme')};"
    "apply();new MutationObserver(apply).observe(root,"
    "{attributes:true,attributeFilter:['data-theme']})})();"
)


# Shortens the benchmark names of the Pivoette tables, which may be long
# paths, in the middle: a name too wide for its column shows as much of its
# start as fits, an ellipsis and its last component, as
# `SingleSource/Benchmarks/Pol…/gemm`. The cell keeps the whole name as its
# text, which a copy takes, and as its title; the short one is drawn over it.
# The tables render in shadow roots, out of reach of the page's CSS and with
# no hook for what a row header shows, so the script gives each table its
# own stylesheet and marks the cells of names, again whenever it renders
# rows anew.
# Shows or hides the whiskers of the per-suite chart: the `ranges` checkbox
# draws its min and max measures (IDS) as a range or not at all, through the
# chart's `marks`, and follows what the editor or its Reset makes of them.
RANGE_SCRIPT = """(()=>{
const box=document.getElementById('ranges'),table=document.getElementById('table0');
if(!box||!table)return;
const ids=IDS;
box.addEventListener('change',()=>{const d=table.display;if(!d)return;
const marks={...(d.chart&&d.chart.marks)};
for(const id of ids)marks[id]=box.checked?'range':'none';
table.display={...d,chart:{...d.chart,marks}}});
table.addEventListener('pivoette-change',()=>{const d=table.display;
const marks=(d&&d.chart&&d.chart.marks)||{};
box.checked=ids.every(id=>marks[id]==='range')});
})();"""


NAME_SCRIPT = """(()=>{
const names=new Set(NAMES);
const css=new CSSStyleSheet();
css.replaceSync("[data-short]::after{content:attr(data-short);position:absolute;"
+"inset:0;padding:inherit;background:inherit;overflow:hidden}"
+"td[data-short]{position:relative}");
const measure=document.createElement('canvas').getContext('2d');
const shorten=(cell,text)=>{
const style=getComputedStyle(cell);
const room=cell.clientWidth-parseFloat(style.paddingLeft)
-parseFloat(style.paddingRight);
measure.font=`${style.fontStyle} ${style.fontWeight} ${style.fontSize} `
+style.fontFamily;
const cut=text.lastIndexOf('/');
const tail='…'+text.slice(cut);
let low=0,high=cut;
while(low<high){const mid=(low+high+1)>>1;
if(measure.measureText(text.slice(0,mid)+tail).width<=room)low=mid;
else high=mid-1}
return text.slice(0,low)+tail};
const mark=root=>{for(const cell of root.querySelectorAll('th,td')){
const text=cell.textContent;
if(names.has(text)){
if(cell.dataset.name===text&&cell.dataset.width==cell.clientWidth)continue;
cell.title=text;cell.dataset.name=text;cell.dataset.width=cell.clientWidth;
if(cell.scrollWidth>cell.clientWidth)cell.dataset.short=shorten(cell,text);
else delete cell.dataset.short;
}else if('name' in cell.dataset){cell.removeAttribute('title');
for(const key of ['name','width','short'])delete cell.dataset[key]}}};
const attach=(table,tries)=>{const root=table.shadowRoot;
if(!root){if(tries)requestAnimationFrame(()=>attach(table,tries-1));return}
root.adoptedStyleSheets=[...root.adoptedStyleSheets,css];
let queued=false;
const run=()=>{queued=false;mark(root)};
const later=()=>{if(!queued){queued=true;requestAnimationFrame(run)}};
new MutationObserver(later).observe(root,
{childList:true,subtree:true,characterData:true});
later()};
for(const table of document.querySelectorAll('pivoette-table'))attach(table,600);
})();"""


def name_script(names: Collection[str]) -> str:
    """NAME_SCRIPT for the benchmark `names` of a page; those without a
    directory are short."""
    listed = json.dumps(sorted(name for name in names if "/" in name))
    return NAME_SCRIPT.replace("NAMES", listed.replace("</", "<\\/"), 1)


# The counters whose ratios the page shows, in the order of its columns:
# cycles lead, then the profiler's instructions (Ir), then perf's.
RATIO_METRICS = ("cycles", "Ir", "instructions")
# A ratio further than this from 1 is a difference the page flags, and
# repetitions that range over more than this of their mean are noisy.
FLAG_MARGIN = 0.01
RATIO_FORMAT = {"options": {"decimals": 3}}


def build_mode(lto: str, pgo: dict[str, Any] | None) -> str:
    """The build mode of a run as the page names it: `plain`, `ThinLTO`,
    `PGO`, `PGO+ThinLTO`, from its --lto and its --pgo record."""
    parts = ["PGO"] if pgo else []
    parts += {"thin": ["ThinLTO"], "full": ["FullLTO"]}.get(lto, [])
    return "+".join(parts) or "plain"


def _ratio_bar(span: float) -> dict[str, object]:
    """Pivoette's `bar` renderer for a ratio of another configuration's
    count to the base's: a mini-bar from a tick at 1, green to the right
    where the base counts less, full at `span` from 1, and the number in
    ink within FLAG_MARGIN of 1."""
    return {
        "fnName": "bar",
        "options": {"center": 1, "span": span, "threshold": FLAG_MARGIN},
    }


def _spread(result: Result | None, event: str) -> float | None:
    """How far the repetitions of a result's `event` range, relative to
    their mean."""
    if result is None or event not in result.spread:
        return None
    low, high = result.spread[event]
    mean = result.counters.get(event)
    return (high - low) / mean if mean else None


def _event_field(event: str) -> str:
    """The part of a field name that names a counter: `branch_misses`."""
    return re.sub(r"\W", "_", event)


@dataclass(slots=True)
class WorkloadTable:
    """The rows of every (mode, workload) of a page, one field per value,
    and what the two tables show of them."""

    rows: list[dict[str, object]]
    # The counters with a ratio in some row, in RATIO_METRICS order.
    ratios: list[str]
    # The counters of the page, those of RATIO_METRICS first.
    events: list[str]
    # The modes in their order of appearance.
    modes: list[str]


def workload_table(
    results: list[Result],
    configs: list[Config],
    suites: dict[str, tuple[str, str]],
    events: tuple[str, ...],
    untimed: set[str],
) -> WorkloadTable:
    """One row per mode and workload: its suite and name, per other
    configuration `k` (1, 2, ...) the ratio of each counter to the base's
    (`r1_cycles`), and per configuration `i` (0 the base) its counts
    (`c0_cycles`, `c0_static_insts`, `c0_bytes`, `c0_compile`), with the
    fields the flags read: `slower1`/`faster1` (1 or 0, by the first
    counter with a ratio), `noise`, `disturbed`, `failed`. Untimed
    workloads have no counters but Ir; missing values are left out."""
    by = {(r.mode, r.benchmark, r.config): r for r in results}
    keys = list(dict.fromkeys((r.mode, r.benchmark) for r in results))
    shown = [e for e in RATIO_METRICS if e in events] + [
        e for e in events if e not in RATIO_METRICS
    ]

    def count(result: Result | None, name: str, event: str) -> float | None:
        if result is None or (event != "Ir" and name in untimed):
            return None
        return result.counters.get(event)

    rows: list[dict[str, object]] = []
    for mode, name in keys:
        mine: list[Result | None] = [
            by.get((mode, name, config.label)) for config in configs
        ]
        row: dict[str, object] = {
            "mode": mode,
            "suite": suites[name][0],
            "benchmark": suites[name][1],
        }
        for k in range(1, len(configs)):
            for event in RATIO_METRICS:
                low, high = count(mine[0], name, event), count(mine[k], name, event)
                if low and high:
                    row[f"r{k}_{event}"] = high / low
        for i, result in enumerate(mine):
            if result is None:
                continue
            for event in shown:
                row[f"c{i}_{_event_field(event)}"] = count(result, name, event)
            for metric, value in result.static.items():
                row[f"c{i}_static_{metric}"] = value
            for metric, _title in CODE_SIZE_METRICS:
                row[f"c{i}_{metric}"] = code_size_total(result, metric)
            row[f"c{i}_compile"] = result.compile_seconds or None
        problems = [
            f"{r.config} {r.status}" + (f": {r.detail}" if r.detail else "")
            for r in mine
            if r is not None and r.status != "ok"
        ]
        row["status"] = "; ".join(problems) or "ok"
        row["failed"] = int(bool(problems))
        profilers = sorted({r.profiler for r in mine if r and "Ir" in r.counters})
        row["profiler"] = "/".join(profilers) or None
        noise = [s for r in mine if (s := _spread(r, "cycles")) is not None]
        row["noise"] = max(noise, default=None)
        row["disturbed"] = max((r.disturbed for r in mine if r), default=0.0)
        rows.append({key: value for key, value in row.items() if value is not None})
    fields = {key for row in rows for key in row}
    ratios = [
        event
        for event in RATIO_METRICS
        if any(re.fullmatch(rf"r\d+_{event}", key) for key in fields)
    ]
    if ratios:
        for row in rows:
            for k in range(1, len(configs)):
                value = row.get(f"r{k}_{ratios[0]}")
                if isinstance(value, float):
                    row[f"slower{k}"] = int(value < 1 - FLAG_MARGIN)
                    row[f"faster{k}"] = int(value > 1 + FLAG_MARGIN)
    modes = list(dict.fromkeys(mode for mode, _ in keys))
    # The modes in their order, the suites by name, in each the worst ratio
    # for the base first and workloads without one last.
    first = f"r1_{ratios[0]}" if ratios else ""
    rows.sort(
        key=lambda row: (
            modes.index(str(row["mode"])),
            str(row["suite"]),
            first not in row,
            row.get(first, 0),
        )
    )
    return WorkloadTable(rows, ratios, shown, modes)


def _ratio_label(event: str, other: str, base: str) -> str:
    return f"{event} {other}/{base}"


def _workload_flags(
    table: WorkloadTable, configs: list[Config]
) -> list[dict[str, object]]:
    """The flag chips of the workload table (Pivoette's `flags` renderer):
    per other configuration whether the base is slower or faster by more
    than FLAG_MARGIN, in cycles or else the first counter measured, and
    whether cycles and Ir moved apart; then noisy, disturbed and failed
    runs."""
    base = configs[0].label
    flags: list[dict[str, object]] = []
    first = table.ratios[0] if table.ratios else None
    margin = f"{FLAG_MARGIN:.0%}"
    for k, other in enumerate(configs[1:], start=1):
        against = f" vs {other.label}" if len(configs) > 2 else ""
        if first is not None:
            field = f"r{k}_{first}"
            what = "cycles" if first == "cycles" else f"{first} counts"
            detail = f"'{first} ' + ((1 / {field} - 1) * 100).toFixed(1) + '%'"
            flags += [
                {
                    "label": f"{base} slower{against}",
                    "when": f"slower{k} == 1",
                    "tone": "bad",
                    "title": f"{base} takes more than {margin} more {what} "
                    f"than {other.label}",
                    "detail": detail,
                },
                {
                    "label": f"{base} faster{against}",
                    "when": f"faster{k} == 1",
                    "tone": "good",
                    "title": f"{base} takes more than {margin} fewer {what} "
                    f"than {other.label}",
                    "detail": detail,
                },
            ]
        if "cycles" in table.ratios and "Ir" in table.ratios:
            cycles, ir = f"r{k}_cycles", f"r{k}_Ir"
            flags.append(
                {
                    "label": f"cycles vs Ir{against}",
                    "when": f"{cycles} != null && {ir} != null && "
                    f"({cycles} - 1) * ({ir} - 1) < 0 && "
                    f"Math.abs({cycles} - 1) > {FLAG_MARGIN} && "
                    f"Math.abs({ir} - 1) > {FLAG_MARGIN}",
                    "tone": "accent",
                    "title": f"cycles and Ir of {other.label}/{base} moved apart, "
                    f"each by more than {margin}: latency or layout, not the "
                    "amount of work",
                    "detail": f"'cycles ' + {cycles}.toFixed(3) + ', Ir ' + "
                    f"{ir}.toFixed(3)",
                },
            )
    if any("noise" in row for row in table.rows):
        flags.append(
            {
                "label": "noisy",
                "when": f"noise > {FLAG_MARGIN}",
                "tone": "warn",
                "title": f"the cycles of a configuration's repetitions range "
                f"over more than {margin} of their mean",
                "detail": "(noise * 100).toFixed(1) + '%'",
            }
        )
    flags += [
        {
            "label": "disturbed",
            "when": f"disturbed > {DISTURBED}",
            "tone": "warn",
            "title": "another thread of the pinned core was busy during a run: "
            "its cycles are too high",
            "detail": "(disturbed * 100).toFixed(0) + '% of a run'",
        },
        {
            "label": "failed",
            "when": "failed == 1",
            "tone": "bad",
            "title": "a configuration failed to build, run or check",
            "detail": "status",
        },
    ]
    return flags


def _ratio_meta(table: WorkloadTable, configs: list[Config]) -> dict[str, object]:
    """The display names of the ratio fields, which charts title their
    panels with."""
    return {
        f"r{k}_{event}": {
            "displayName": _ratio_label(event, other.label, configs[0].label)
        }
        for event in table.ratios
        for k, other in enumerate(configs[1:], start=1)
    }


def summary_bundle(table: WorkloadTable, configs: list[Config]) -> dict[str, object]:
    """The page's first table, drawn as a chart: per suite, in order of
    name, the geometric means of the cycles and Ir ratios to the base, a
    bar per build mode and a panel per counter, the bars growing from 1,
    and the lowest and highest workload's ratio as a whisker across each.
    The editor shows it as a table too, with a total over all suites."""
    base = configs[0].label
    events = [event for event in table.ratios if event in ("cycles", "Ir")]
    columns: list[dict[str, object]] = []
    for event in events:
        for k, other in enumerate(configs[1:], start=1):
            label = _ratio_label(event, other.label, base)
            columns.append(
                {
                    "id": f"g{k}_{event}",
                    "source": f"r{k}_{event}",
                    "label": label,
                    "agg": "geomean",
                    "format": RATIO_FORMAT,
                    "render": _ratio_bar(0.1),
                }
            )
            # The lowest and highest workload: a whisker across the bar.
            columns += [
                {
                    "id": f"{agg}{k}_{event}",
                    "source": f"r{k}_{event}",
                    "label": f"{event} {agg}"
                    + (f" {other.label}" if len(configs) > 2 else ""),
                    "agg": agg,
                    "format": RATIO_FORMAT,
                }
                for agg in ("min", "max")
            ]
    suites = {row["suite"] for row in table.rows}
    return {
        "title": f"per suite: geometric means of the ratios to {base}",
        "data": {"rows": table.rows},
        "meta": _ratio_meta(table, configs),
        "view": {
            "pivotRows": [{"field": "suite", "sort": "asc"}],
            "pivotColumns": [{"field": "mode"}],
            "columns": columns,
            "showSummary": True,
        },
        "display": {
            "as": "chart",
            "frameless": True,
            "header": "plain",
            "chart": {
                "baseline": 1,
                "symmetric": True,
                "colors": "series",
                "barOrder": table.modes,
                # The whiskers start hidden (RANGE_SCRIPT shows them); the
                # hover readout and the table still list the extremes.
                "marks": {
                    str(column["id"]): "none"
                    for column in columns
                    if column["agg"] in ("min", "max")
                },
            },
        },
        "height": min(1600, 120 + len(suites) * (10 + 18 * len(table.modes))),
    }


def workloads_bundle(table: WorkloadTable, configs: list[Config]) -> dict[str, object]:
    """The page's second table: every workload, flat, its mode and suite
    blanked where the row above shows the same; the ratios to the base,
    cycles and Ir first, as mini-bars, the flags, the other ratios, then
    each configuration's counts, static counts, code sizes and compile
    time, the status and the Ir profiler. In the order of the rows, until a
    click on a header sorts them."""
    base = configs[0].label
    others = list(enumerate(configs[1:], start=1))
    fields = {key for row in table.rows for key in row}
    index = [
        *([{"id": "mode"}] if len(table.modes) > 1 else []),
        {"id": "suite"},
        {"id": "benchmark"},
    ]

    def ratios(events: list[str]) -> list[dict[str, object]]:
        return [
            {
                "id": f"r{k}_{event}",
                "label": _ratio_label(event, other.label, base),
                "format": RATIO_FORMAT,
                "render": _ratio_bar(0.25),
            }
            for event in events
            for k, other in others
        ]

    flags = _workload_flags(table, configs)
    counts: list[dict[str, object]] = []
    meta = _ratio_meta(table, configs)
    for event in table.events:
        for i, config in enumerate(configs):
            field = f"c{i}_{_event_field(event)}"
            if field in fields:
                meta[field] = {"scale": ["mega"], "kind": ["count"]}
                counts.append(
                    {
                        "id": field,
                        "label": f"{event} {config.label}",
                        "factor": 1e-6,
                        "format": HTML_COUNT_FORMAT,
                    }
                )
    labels = {"insts": "static insts", "jmp": "jmp", "rsp": "(%rsp)"}
    for metric, label in [
        *((f"static_{m}", t) for m, t in labels.items()),
        *CODE_SIZE_METRICS,
    ]:
        for i, config in enumerate(configs):
            if f"c{i}_{metric}" in fields:
                counts.append(
                    {
                        "id": f"c{i}_{metric}",
                        "label": f"{label} {config.label}",
                        "format": HTML_COUNT_FORMAT,
                    }
                )
    for i, config in enumerate(configs):
        if f"c{i}_compile" in fields:
            counts.append(
                {
                    "id": f"c{i}_compile",
                    "label": f"compile s {config.label}",
                    "format": {"options": {"decimals": 1}},
                }
            )
    return {
        "title": f"workloads: ratios to {base}, flags, then the counts",
        "data": {"rows": table.rows},
        "meta": meta,
        "view": {
            "columns": [
                *index,
                *ratios([e for e in table.ratios if e in ("cycles", "Ir")]),
                {
                    "id": "flags",
                    # The number of flags raised, which a click on the header
                    # sorts by.
                    "compute": " + ".join(
                        f"(({flag['when']}) ? 1 : 0)" for flag in flags
                    ),
                    "render": {"fnName": "flags", "options": {"flags": flags}},
                },
                *ratios([e for e in table.ratios if e not in ("cycles", "Ir")]),
                *counts,
                {"id": "status"},
                *(
                    [{"id": "profiler", "label": "Ir profiler"}]
                    if "profiler" in fields
                    else []
                ),
            ],
        },
        "display": {
            "indexColumns": len(index),
            "frameless": True,
            "header": "plain",
            "scalePlacement": "header",
        },
        # As tall as its rows: the page scrolls, not the table.
        "height": "none",
    }


# The page's look, after Pivoette's compiler example: the page's own
# background under the tables, the index columns and the headers alike, set
# through the `--pivoette-*` inputs that custom properties carry into the
# tables' shadow roots; the ratio and flag colours are Pivoette's. Notes take
# Pivoette's warning colours.
PAGE_STYLE = (
    ":root{color-scheme:light dark;"
    "--bg:light-dark(#fff,#0f0f10);--fg:light-dark(#1d1d1f,#f2f2f7);"
    "--muted:light-dark(#6e6e73,#a1a1a6);"
    "--warn:light-dark(#8a5a00,#f1c463);--warn-bg:light-dark(#fdf1d6,#3a2f14)}"
    ":root[data-theme=dark]{color-scheme:dark}"
    ":root[data-theme=light]{color-scheme:light}"
    "*{box-sizing:border-box}"
    "body{margin:0;padding:48px 32px 72px;background:var(--bg);color:var(--fg);"
    "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;"
    "font-size:14px;line-height:1.5}"
    "h1{margin:0 0 6px;font-size:24px;font-weight:650;letter-spacing:-.01em}"
    "p.subtitle{margin:0 0 32px;color:var(--muted);font-size:13px}"
    "h2{margin:40px 0 4px;font-size:12px;font-weight:650;color:var(--muted);"
    "text-transform:uppercase;letter-spacing:.06em}"
    "p.caption{margin:0;max-width:920px;color:var(--muted);font-size:13px}"
    "label.toggle{display:inline-flex;gap:6px;align-items:center;"
    "margin:14px 0 0;font-size:13px;color:var(--muted);cursor:pointer}"
    "pivoette-table,pivoette-editor{--pivoette-bg:var(--bg);"
    "--pivoette-index-bg:var(--bg);--pivoette-header-bg:var(--bg)}"
    "pivoette-table{display:block;margin:10px 0 22px}"
    "pivoette-editor{display:block;margin:16px 0 0}"
    # The workload table as wide as its columns, so that the page scrolls
    # sideways too and the table has no scroll bars of its own.
    "#table1{width:max-content;min-width:100%}"
    ".note{max-width:920px;margin:16px 0;padding:10px 14px;border-radius:8px;"
    "background:var(--warn-bg);color:var(--warn);font-size:13px;"
    "overflow-wrap:anywhere}"
    ".note ul{margin:6px 0 0;padding-left:18px}"
)


def write_html_report(
    path: Path,
    results: list[Result],
    configs: list[Config],
    events: tuple[str, ...],
    untimed: set[str],
    *,
    external: Collection[str] = (),
    pivoette: str | None = None,
    sources: list[str] | None = None,
    pgo: dict[str, Any] | None = None,
) -> None:
    """The results as an HTML page of two Pivoette tables: per mode and
    suite the geometric means of the ratios to the first configuration
    (summary_bundle()), then every workload with its ratios, flags and
    counts (workloads_bundle()), and below them the same disturbed-run, PGO
    and failure notes report() prints as text. With `pivoette`, the
    library's source, the page carries it instead of loading it from
    PIVOETTE_ELEMENT; `sources` names the saved results it shows; `pgo`,
    the run's --pgo record, adds its notes."""
    benchmarks = list(dict.fromkeys(r.benchmark for r in results))
    base = configs[0].label
    suites = benchmark_suites(benchmarks, external)
    table = workload_table(results, configs, suites, events, untimed)
    sized = any(r.code_size for r in results)
    workloads = len(table.rows)
    tables = [
        (
            summary_bundle(table, configs),
            "Ratios are another configuration's count over "
            f"{base}'s: a bar to the right of 1, {base} counts less. "
            + ("One bar per build mode, " if len(table.modes) > 1 else "Bars are ")
            + "the geometric mean; min/max adds whiskers from the lowest to "
            "the highest workload. Edit shows the same numbers as a table, "
            "with a total.",
        ),
        (
            workloads_bundle(table, configs),
            "One row per workload"
            + (" and mode" if len(table.modes) > 1 else "")
            + "; click a header to sort, Edit to filter, pivot or chart. "
            "Counts are means over the repetitions, in millions."
            + (f" Sizes are the {code_size_title(results)}." if sized else ""),
        ),
    ]
    versus = " vs ".join(c.label for c in configs)
    plural = "" if workloads == 1 else "s"
    subtitle = f"{workloads} workload{plural} &middot; {versus}"
    if len(table.modes) > 1 or table.modes != ["plain"]:
        subtitle += " &middot; " + html.escape(", ".join(table.modes))
    if sources:
        named = ", ".join(sources) if len(sources) <= 4 else f"{len(sources)} files"
        subtitle += " &middot; from " + html.escape(named)
    parts = [
        "<!doctype html><meta charset=utf-8><meta name=viewport "
        'content="width=device-width, initial-scale=1">',
        "<title>Benchmark Results</title>",
        f"<style>{PAGE_STYLE}</style>",
        "<h1>Benchmark Results</h1>",
        f"<p class=subtitle>{subtitle}</p>",
    ]
    ranges = [
        str(column["id"])
        for column in tables[0][0]["view"]["columns"]  # ty: ignore[not-subscriptable]
        if column["agg"] in ("min", "max")
    ]
    for number, (bundle, caption) in enumerate(tables):
        parts.append(f"<h2>{html.escape(str(bundle['title']))}</h2>")
        parts.append(f"<p class=caption>{html.escape(caption)}</p>")
        if number == 0 and ranges:
            parts.append(
                "<label class=toggle><input type=checkbox id=ranges> min/max</label>"
            )
        parts.append(_embed_bundle(bundle, f"table{number}"))
    note = disturbed_note(results)
    if note:
        parts.append(f'<div class="note">! {html.escape(note)}</div>')
    if pgo:
        parts.append('<div class="note"><strong>PGO</strong><ul>')
        parts.extend(f"<li>{html.escape(line)}</li>" for line in pgo_notes(pgo))
        parts.append("</ul></div>")
    problems = [r for r in results if r.status != "ok"]
    if problems:
        parts.append('<div class="note"><strong>problems</strong><ul>')
        parts.extend(
            f"<li>{html.escape(problem_line(r))}"
            + (f" ({html.escape(r.mode)})" if len(table.modes) > 1 else "")
            + "</li>"
            for r in problems
        )
        parts.append("</ul></div>")
    # The library must load after the <pivoette-table> markup: it registers
    # the element via customElements.define() as soon as it runs, which
    # upgrades every matching element already in the tree at that point. Any
    # earlier and the parser would upgrade each element right after its
    # opening tag, before its <script type="application/json"> child exists.
    if pivoette is None:
        parts.append(f'<script src="{PIVOETTE_ELEMENT}"></script>')
    else:
        # Neither may end or comment out the script element; both escapes
        # mean the same in strings, templates and regular expressions.
        inline = re.sub(r"</(script)", r"<\\/\1", pivoette, flags=re.IGNORECASE)
        inline = inline.replace("<!--", r"<\x21--")
        parts.append(f"<script>{inline}</script>")
    parts.append(f"<script>{THEME_SCRIPT}</script>")
    if ranges:
        script = RANGE_SCRIPT.replace("IDS", json.dumps(ranges), 1)
        parts.append(f"<script>{script}</script>")
    shown = {name for _suite, name in suites.values()}
    parts.append(f"<script>{name_script(shown)}</script>")
    write_atomically(path, "\n".join(parts))


# ------------------------------------------------------------ saved results


def result_from_json(data: dict[str, Any]) -> Result:
    """A Result from its --json form, without the profiles, which no report
    reads. Fields that another version of bench.py wrote and this one does
    not know are dropped; those it did not write keep their defaults."""
    known = {f.name for f in fields(Result)} - {"profiles"}
    values = {key: value for key, value in data.items() if key in known}
    values["spread"] = {
        event: (low, high) for event, (low, high) in values.get("spread", {}).items()
    }
    sizes = {f.name for f in fields(asm_summary.CodeSize)}
    values["code_size"] = {
        function: asm_summary.CodeSize(
            **{key: value for key, value in size.items() if key in sizes}
        )
        for function, size in values.get("code_size", {}).items()
    }
    return Result(**values)


def merge_result(into: Result, other: Result) -> None:
    """Add another run's results of the same benchmark and configuration to
    `into`: its counters replace those of the same name, its static counts,
    code sizes and instruction classes `into`'s where it has them, and the
    first failure stays."""
    into.counters.update(other.counters)
    into.spread.update(other.spread)
    if "Ir" in other.counters:
        into.profiler = other.profiler
    if other.static:
        into.static = other.static
    if other.code_size:
        into.code_size = other.code_size
        into.code_padding = other.code_padding
    if other.instruction_summary:
        into.instruction_summary = other.instruction_summary
    into.compile_seconds = into.compile_seconds or other.compile_seconds
    into.disturbed = max(into.disturbed, other.disturbed)
    if into.status == "ok" and other.status != "ok":
        into.status = other.status
        into.detail = other.detail


def command_external_suites(command: str) -> set[str]:
    """The names of the external suites a recorded bench.py command line
    names, for results from before the JSON recorded them; an unnamed suite
    is named after a build directory the command does not show."""
    words = shlex.split(command)
    specs = [
        value
        for option, value in pairwise(words)
        if option in ("--external", "--external-flake")
    ] + [
        word.partition("=")[2]
        for word in words
        if word.startswith(("--external=", "--external-flake="))
    ]
    return {spec.partition("=")[0] for spec in specs if "=" in spec}


def command_option(command: str, option: str) -> str | None:
    """The last value a recorded bench.py command line gives `option`
    (`--pgo train` or `--pgo=train`), or None."""
    words = shlex.split(command)
    values = [value for name, value in pairwise(words) if name == option] + [
        word.partition("=")[2] for word in words if word.startswith(option + "=")
    ]
    return values[-1] if values else None


def saved_build_mode(data: dict[str, Any]) -> str:
    """The build mode of a --json file: from its `lto` and `pgo` records,
    or where a copy left them out, from the options of its recorded
    command."""
    command = str(data.get("command", ""))
    lto = data.get("lto") or command_option(command, "--lto") or "off"
    pgo = data.get("pgo")
    if not isinstance(pgo, dict):
        option = command_option(command, "--pgo")
        pgo = {"mode": option} if option not in (None, "off") else None
    return build_mode(str(lto), pgo)


@dataclass(slots=True)
class SavedResults:
    results: list[Result]
    # In the order of their first appearance; the first is the base.
    configs: list[Config]
    external: set[str]
    # The --pgo records of the files, their programs merged.
    pgo: dict[str, Any] | None = None


def load_saved_results(paths: list[Path]) -> SavedResults:
    """The results of --json files, those of the same build mode, benchmark
    and configuration merged (merge_result(), the later file's counters
    taking precedence). A file's mode comes from its --lto and --pgo
    records (saved_build_mode())."""
    by: dict[tuple[str, str, str], Result] = {}
    configs: dict[str, Config] = {}
    external: set[str] = set()
    pgo: dict[str, Any] | None = None
    for path in paths:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            fail(f"{path}: {error}")
        if not isinstance(data, dict) or not isinstance(data.get("results"), list):
            fail(f"{path}: not the --json results of bench.py")
        for config in data.get("configs", []):
            configs.setdefault(
                config["label"],
                Config(config["label"], config["kind"], Path(config["root"])),
            )
        external.update(data.get("external_suites", ()))
        if isinstance(record := data.get("pgo"), dict):
            if pgo is None:
                pgo = {**record, "programs": {}}
            elif record.get("mode") not in str(pgo.get("mode")).split("/"):
                pgo["mode"] = f"{pgo.get('mode')}/{record.get('mode')}"
            pgo["programs"].update(record.get("programs", {}))
        external.update(command_external_suites(data.get("command", "")))
        mode = saved_build_mode(data)
        for item in data["results"]:
            result = result_from_json(item)
            result.mode = mode
            configs.setdefault(result.config, Config(result.config, "unknown"))
            key = (mode, result.benchmark, result.config)
            if key in by:
                merge_result(by[key], result)
            else:
                by[key] = result
    if not by:
        fail("the saved results have no benchmarks")
    return SavedResults(list(by.values()), list(configs.values()), external, pgo)


def saved_events(results: list[Result]) -> tuple[str, ...]:
    """The counters of saved results, perf's default events in their order
    first and the profiler's Ir last."""
    names = {name for r in results for name in r.counters}
    return (
        *(event for event in DEFAULT_EVENTS if event in names),
        *sorted(names - {*DEFAULT_EVENTS, "Ir"}),
        *(("Ir",) if "Ir" in names else ()),
    )


def write_saved_report(paths: list[Path], output: Path, pivoette: str) -> None:
    """--from-json: the --html page of saved results, with the Pivoette
    library from `pivoette` in it, without compiling or running anything."""
    saved = load_saved_results(paths)
    write_html_report(
        output,
        saved.results,
        saved.configs,
        saved_events(saved.results),
        set(),
        external=saved.external,
        pivoette=pivoette_source(pivoette),
        sources=[path.name for path in paths],
        pgo=saved.pgo,
    )
    benchmarks = len({r.benchmark for r in saved.results})
    info(
        f"{output}: {benchmarks} benchmarks, "
        + ", ".join(c.label for c in saved.configs)
    )


def positive_int(text: str) -> int:
    """An argparse type: a whole number of at least 1."""
    try:
        value = int(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"not a number: {text!r}") from None
    if value < 1:
        raise argparse.ArgumentTypeError(f"must be at least 1: {value}")
    return value


# The requests in flight per compilation slot of the server: a few more
# than its slots, so that a slot freed is taken again without waiting for
# the next request to arrive.
REMOTE_JOBS_PER_SLOT = 1.3


def default_remote_jobs() -> int:
    """--remote-jobs without a value: `REMOTE_JOBS_PER_SLOT` times the
    slots LLPC_SERVER's GET /v1/info reports (a multiplexer's for all its
    revisions), rounded up; the number of CPUs without a server, or when
    it does not answer, which the first compilation then reports."""
    cpus = os.cpu_count() or 4
    endpoint = os.environ.get("LLPC_SERVER")
    if not endpoint:
        return cpus
    try:
        slots = request_json(endpoint, "/v1/info", timeout=10).get("jobs")
    except (RuntimeError, OSError):
        return cpus
    if not isinstance(slots, int) or isinstance(slots, bool) or slots < 1:
        return cpus
    return math.ceil(REMOTE_JOBS_PER_SLOT * slots)


def resolve_jobs(args: argparse.Namespace) -> None:
    """Fill in the defaults of --build-jobs, --profile-jobs and
    --remote-jobs. None of them enters a cache key."""
    cpus = os.cpu_count() or 4
    if args.build_jobs is None:
        args.build_jobs = cpus
    if args.profile_jobs is None:
        args.profile_jobs = cpus
    if args.remote_jobs is None:
        args.remote_jobs = default_remote_jobs()
    if os.environ.get("LLPC_SERVER"):
        info(f"remote jobs: {args.remote_jobs}")


def status_interval(text: str) -> float:
    """An argparse type: --status-interval's duration in seconds."""
    try:
        return bench_status.parse_duration(text)
    except ValueError as error:
        raise argparse.ArgumentTypeError(str(error)) from None


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("benchmarks", nargs="*", help="names, paths or FILE.ll[:ARGS]")
    parser.add_argument(
        "-c",
        "--config",
        action="append",
        help="llpc, llpc:PATH or llc (llc -O3), optionally LABEL=...; llpc "
        "takes cg_test.py options as @ARG suffixes; repeatable (default: llpc "
        "and llc)",
    )
    parser.add_argument(
        "--core",
        choices=("p", "e", "any"),
        default="p",
        help="perf core type (default: p); choose a quiet physical core within "
        "launch affinity; any disables pinning",
    )
    parser.add_argument("--cpu", type=int, help="pin perf to this CPU instead")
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
        help="comma-separated perf events (default: %(default)s); "
        "'' disables perf and implies --profile",
    )
    parser.add_argument("--suite", type=Path, default=DEFAULT_SUITE)
    parser.add_argument(
        "--external",
        action="append",
        default=[],
        metavar="[NAME=]BUILD_DIR",
        help="discover tests in a configured external CMake build; repeatable",
    )
    parser.add_argument(
        "--external-flake",
        action="append",
        default=[],
        metavar="[SUITE=]DIR[#PACKAGE]",
        help="build a locked suite flake and use its output as --external; "
        "repeatable (default package: benchmark)",
    )
    parser.add_argument(
        "--toolchain",
        default=toolchain.DEFAULT_TOOLCHAIN,
        help="where clang, clang++, llc and objdump come from: llvm21 or llvm23, "
        "the flake's pinned bench-llvm21 or bench-llvm23 (built with Nix once "
        "per --state), path, the ones on PATH, or path:DIR "
        "(default: %(default)s)",
    )
    parser.add_argument(
        "--host-path",
        action="store_true",
        help="run every tool with the shell's PATH and environment, as found "
        "there, instead of the root flake's bench-path (built with Nix once "
        "per --state) for all but perf, git and nix; for a machine without "
        'Nix or the flake (doc/bench.md, "PATH"; implied by --toolchain path)',
    )
    parser.add_argument(
        "--lto",
        choices=LTO_MODES,
        default="off",
        help="compile each program as LTO would, stopped before code "
        "generation, and give that IR to every configuration: thin or full "
        "(doc/bench_lto.md; default: %(default)s)",
    )
    parser.add_argument(
        "--pgo",
        default="off",
        metavar="{off,train,path:FILE}",
        help="profile-guided IR for every configuration: train builds each "
        "program instrumented with clang, runs it on its training input and "
        "compiles the IR with the profile; path:FILE uses a .profdata file "
        "(doc/bench_pgo.md; default: %(default)s)",
    )
    parser.add_argument(
        "--pgo-train-input",
        choices=PGO_TRAIN_CHOICES,
        help="with --pgo train: the training input of every program instead "
        "of its pgo_train setting (auto: the SMALL_PROBLEM_SIZE input where "
        "it leaves the code alone, else the measured one)",
    )
    parser.add_argument(
        "--pgo-check-determinism",
        action="store_true",
        help="with --pgo train: train twice, require the same profile, and "
        "replace the cached one",
    )
    parser.add_argument(
        "--march",
        default="native",
        help="-march for building the IR, '' for none, and options that "
        "follow it, as 'haswell -mtune=znver4' (default: %(default)s)",
    )
    parser.add_argument(
        "--cflags",
        default="",
        help="further compiler options for building the IR and GCC's code, "
        "as '-ffast-math -ffp-contract=fast'; cached apart from runs "
        "without them",
    )
    parser.add_argument(
        "--set", type=Path, help="benchmark list (default: scripts/benchmarks.toml)"
    )
    parser.add_argument(
        "--code-size",
        choices=(*CODE_SIZES, "all"),
        default=None,
        help="which entries of the set run without names: small, the "
        "SingleSource programs (default), medium, the MultiSource ones, or all",
    )
    parser.add_argument(
        "--include-unsuitable",
        action="store_true",
        help="include LLVM programs excluded by upstream benchmarking-only mode "
        "or marked skipped in the set; for explicit coverage/debugging runs",
    )
    parser.add_argument(
        "--state",
        "--build",
        dest="build",
        type=Path,
        default=DEFAULT_BUILD,
        help="artifact store (default: %(default)s); --build is an alias",
    )
    parser.add_argument(
        "--work-name",
        default="work",
        help="group for retained private run directories under --state "
        "(default: %(default)s); each invocation gets a unique run-* child",
    )
    parser.add_argument(
        "--remeasure-perf",
        action="store_true",
        help="collect fresh perf samples even when cached results exist",
    )
    parser.add_argument(
        "--no-gc",
        action="store_true",
        help="skip the eviction of old cache entries at the end of the run",
    )
    parser.add_argument(
        "--gc",
        action="store_true",
        help="only evict old cache entries from --state, then exit",
    )
    parser.add_argument(
        "--gc-dry-run",
        action="store_true",
        help="with --gc: list what would be evicted, remove nothing",
    )
    parser.add_argument(
        "--max-age",
        type=bench_cache.parse_age,
        default=bench_cache.DEFAULT_MAX_AGE,
        metavar="AGE",
        help="evict entries unused for AGE (30d, 12h, ...; default 30 days)",
    )
    parser.add_argument(
        "--max-size",
        type=bench_cache.parse_size,
        metavar="SIZE",
        help="then evict the least recently used entries until the state "
        "fits in SIZE (200G, 500M, ...; default 200 GiB, less where that "
        "would leave under 10%% of the file system free)",
    )
    parser.add_argument(
        "--state-usage",
        action="store_true",
        help="print the size of --state per artifact kind, then exit",
    )
    jobs = parser.add_argument_group(
        "parallelism",
        "One limit per resource; there is no -j. Timing has no limit to set:\n"
        "the timed programs run one at a time, and each fresh measurement\n"
        'takes perf.lock (doc/bench.md, "What runs side by side").',
    )
    jobs.add_argument(
        "--build-jobs",
        type=positive_int,
        metavar="N",
        help="local work at once: compiling IR (clang) and assembly (llpc, "
        "llc, gcc), PGO training builds, linking and output checks of "
        "untimed runs (default: the number of CPUs)",
    )
    jobs.add_argument(
        "--profile-jobs",
        type=positive_int,
        metavar="N",
        help="profiler runs at once (DynamoRIO, callgrind, bolt); PGO "
        "training takes at most this many and --build-jobs (default: the "
        "number of CPUs). Parallel profiler runs give the same instruction "
        "counts as serial ones: the main image's count is exact; the "
        "loader's and libc's startup instructions differ by a few with the "
        "core type a run lands on (doc/benchmark_log.md, 2026-11-17 06:40 "
        "UTC)",
    )
    jobs.add_argument(
        "--remote-jobs",
        type=positive_int,
        metavar="N",
        help="llpc compile requests in flight to LLPC_SERVER (default: 1.3 "
        "times the jobs its GET /v1/info reports, rounded up; the number of "
        "CPUs without LLPC_SERVER or when the server does not answer). This "
        "only bounds the requests: the server limits its own compilations",
    )
    progress = parser.add_argument_group(
        "progress",
        "Progress goes to stderr; stdout keeps the result tables (and --json\n"
        "its file). Each line of it starts with its kind (status, suite,\n"
        "slowest) and has fields in a fixed order. The same events go to\n"
        "status.jsonl in the run's work directory, one JSON object per line.",
    )
    progress.add_argument(
        "--status-interval",
        type=status_interval,
        default=bench_status.DEFAULT_INTERVAL,
        metavar="DURATION",
        help="print a status block every DURATION (300, 300s, 5m, 1h; 0 for "
        "none; default 5m): elapsed time, the active phases, each phase's "
        "jobs done of all, since the last block, rate and ETA, the build, "
        "profiler and timing jobs left, the failures, and every job over "
        "two minutes that is running, waiting for a busy compile server, "
        "or finished since the last block. A line per suite when its "
        "workloads are done, and at the end a final block with the five "
        "slowest compile, fresh timing and fresh profiling actions",
    )
    progress.add_argument(
        "-q",
        "--quiet",
        action="store_true",
        help="no progress or informational lines (status blocks, suite "
        "lines, setup and toolchain lines): the result tables, warnings, "
        "failures and errors only. --json and status.jsonl are still "
        "written",
    )
    parser.add_argument("--no-run", action="store_true", help="build and check only")
    parser.add_argument(
        "--allow-dirty",
        action="store_true",
        help="compile an llpc checkout with uncommitted changes, from a snapshot",
    )
    parser.add_argument(
        "--profile",
        "--callgrind",
        dest="callgrind",
        action="store_true",
        help="also collect executed instruction counts (event Ir)",
    )
    parser.add_argument(
        "--profile-summary",
        "--callgrind-summary",
        dest="callgrind_summary",
        action="store_true",
        help="print executed instruction classes; implies --profile",
    )
    parser.add_argument(
        "--exact",
        action="store_true",
        help="comma-separated exact counts in --profile-summary tables "
        "(default: k/M/G); JSON counts remain integers",
    )
    parser.add_argument(
        "--summary-top",
        type=int,
        default=10,
        help="hot functions per instruction summary (default: 10)",
    )
    parser.add_argument(
        "--instruction-db",
        type=Path,
        help="append each instruction's selected-profiler count to this DuckDB "
        "database; implies --profile and needs the bench dependency group",
    )
    parser.add_argument(
        "--code-bytes",
        action="store_true",
        help="code size without alignment padding: instructions and bytes of "
        "each function, and of the instructions that ran, from the selected "
        "profiler; implies --profile unless --no-run",
    )
    parser.add_argument(
        "--include-padding",
        action="store_true",
        help="--code-bytes counts alignment padding (nops) as well",
    )
    parser.add_argument(
        "--profiler",
        choices=("dynamorio", "callgrind", "bolt"),
        default="dynamorio",
        help="instruction profiler (default: dynamorio, built with Nix); "
        "use callgrind if DynamoRIO rejects the workload; bolt counts the "
        "executable's own functions only (llvm-bolt from LLVM_BOLT or PATH)",
    )
    parser.add_argument("--json", type=Path, help="write the results here")
    parser.add_argument(
        "--html", type=Path, help="write the Pivoette report page (two tables) here"
    )
    parser.add_argument(
        "--inline-pivoette",
        nargs="?",
        const=PIVOETTE_ELEMENT,
        metavar="SRC",
        help="put the Pivoette library into the --html page instead of "
        "loading it from PIVOETTE_ELEMENT, from that URL or SRC (a URL or "
        "a file), so that the page needs no network",
    )
    parser.add_argument(
        "--from-json",
        type=Path,
        action="append",
        metavar="RESULTS",
        help="write the --html page of saved --json results instead of "
        "running anything; repeatable, merging the files; implies "
        "--inline-pivoette",
    )
    return parser


def main() -> None:
    args = build_parser().parse_args()
    args.march = build_march(args.march, args.cflags)
    global QUIET
    QUIET = args.quiet
    if args.from_json:
        if args.benchmarks or not args.html:
            fail("--from-json takes no benchmark names and needs --html")
        write_saved_report(
            args.from_json,
            args.html,
            args.inline_pivoette or PIVOETTE_ELEMENT,
        )
        return
    args.pgo, args.pgo_path = parse_pgo(args.pgo)
    if args.pgo != "train" and (args.pgo_train_input or args.pgo_check_determinism):
        fail("--pgo-train-input and --pgo-check-determinism need --pgo train")
    args.events = tuple(e for e in args.events.split(",") if e)
    if not args.events and not args.no_run:
        args.callgrind = True
    args.suite = args.suite.expanduser().resolve()
    args.build = args.build.expanduser().resolve()
    if args.state_usage or args.gc or args.gc_dry_run:
        if args.benchmarks:
            fail("--state-usage and --gc take no benchmark names")
        if args.state_usage:
            print(bench_cache.usage_report(args.build))
        if args.gc or args.gc_dry_run:
            print_collection(args, dry_run=args.gc_dry_run)
        return
    if (
        not args.work_name
        or Path(args.work_name).name != args.work_name
        or args.work_name in (".", "..", *bench_cache.RESERVED)
    ):
        fail(
            "--work-name must be a single directory name outside reserved state entries"
        )
    args.build.mkdir(parents=True, exist_ok=True)
    if args.repeat < 1:
        fail("--repeat must be at least 1")
    if args.offsets < 1:
        fail("--offsets must be at least 1")
    if args.summary_top < 0:
        fail("--summary-top must be nonnegative")
    if args.callgrind_summary:
        if args.no_run:
            fail("--profile-summary/--callgrind-summary needs the programs to run")
        args.callgrind = True
    if args.include_padding and not args.code_bytes:
        fail("--include-padding needs --code-bytes")
    if args.code_bytes and not args.no_run:
        args.callgrind = True
    if args.instruction_db:
        if args.no_run:
            fail("--instruction-db needs the programs to run")
        # Before the runs, which may take long.
        import_duckdb()
        args.instruction_db = args.instruction_db.expanduser().resolve()
        args.callgrind = True

    if args.toolchain == "path" and not args.host_path:
        # The compilers come from the shell's PATH, and with them the rest.
        info("--toolchain path: tools from the shell's PATH")
        args.host_path = True
    configure_path(
        args.host_path,
        args.build,
        bolt=bool(args.callgrind and args.profiler == "bolt"),
    )
    require_run_tools(args)
    configure_toolchain(args.toolchain, args.build)
    resolve_jobs(args)
    args.work_name = create_work_directory(args.build, args.work_name)
    info(f"artifacts: {args.build / args.work_name}")
    try:
        run_benchmarks(args)
    finally:
        # Also after failed programs, which end the run with status 1.
        if summary := cache_use_summary():
            info(summary)
        if not args.no_gc:
            print_collection(args, dry_run=False)


def print_collection(args: argparse.Namespace, *, dry_run: bool) -> None:
    """Evict old entries from the state (doc/bench.md, "Eviction") and say
    what went; a dry run lists them."""
    collection = bench_cache.collect_garbage(
        args.build, max_age=args.max_age, max_size=args.max_size, dry_run=dry_run
    )
    if dry_run:
        for unit in collection.removed:
            print(
                f"{bench_cache.format_size(unit.freed):>11}  {unit.kind:16} "
                f"{unit.paths[0]}"
            )
    info(collection.summary(dry_run=dry_run))


def prepare_benchmark(
    benchmark: Benchmark, runtime: Path | None = None, state: Path | None = None
) -> str | None:
    """Generate shared inputs under their artifact lock, then copy privately."""
    lock = file_lock(benchmark.setup_lock) if benchmark.setup_lock else nullcontext()
    with lock:
        reference = _prepare_benchmark(benchmark)
        if runtime is not None:
            assert state is not None
            isolate_runtime(benchmark, runtime, state)
        return reference


def runtime_ignore(directory: str, names: list[str], state: Path) -> list[str]:
    """Exclude build machinery and a nested state store from runtime copies."""
    return [
        name
        for name in names
        if name in (".git", ".venv", "__pycache__", "CMakeFiles")
        or state.resolve().is_relative_to((Path(directory) / name).resolve())
    ]


def isolate_runtime(benchmark: Benchmark, directory: Path, state: Path) -> None:
    """Give all configurations of this program private writable runtime data,
    in a directory of the same name as the suite's: lambda prints the name of
    the directory it runs in."""
    # Keep the joined spelling: %S paths may traverse symlinked directories.
    source = (
        benchmark.run_directory.absolute()
        if benchmark.external_build is not None
        else benchmark.run_directory.resolve()
    )
    directory = directory / source.name
    shutil.copytree(
        source, directory, ignore=functools.partial(runtime_ignore, state=state)
    )
    if benchmark.external_build is not None:
        # copytree preserves store permissions; only our private copy is writable.
        for path in [directory, *directory.rglob("*")]:
            path.chmod(stat.S_IMODE(path.stat().st_mode) | stat.S_IWUSR)
        (directory / "Output").mkdir(exist_ok=True)
    benchmark.runtime_origin = str(source)
    benchmark.runtime_files = tuple(
        (str(path.relative_to(directory)), file_hash(path))
        for path in sorted(directory.rglob("*"))
        if path.is_file()
    )
    if benchmark.stdin and benchmark.stdin.absolute().is_relative_to(source):
        benchmark.stdin = directory / benchmark.stdin.absolute().relative_to(source)
    if benchmark.reference and benchmark.reference.absolute().is_relative_to(source):
        benchmark.reference = directory / benchmark.reference.absolute().relative_to(
            source
        )
    if benchmark.external_build is not None:
        remap_external_runtime(benchmark, source, directory)
    benchmark.workdir = directory
    benchmark.setup = None


def _prepare_benchmark(benchmark: Benchmark) -> str | None:
    """Prepare runtime data and read the reference before compiling a program.

    Failed generated-input commands must not leave a missing reference to
    abort the whole run. The caller reports SETUP and continues with others.
    """
    if benchmark.unavailable:
        raise RuntimeError(benchmark.unavailable)
    if benchmark.setup:
        result = subprocess.run(  # noqa: S602
            benchmark.setup,
            shell=True,
            # The flake's shell rather than the host's /bin/sh.
            executable=shutil.which("sh", path=build_env().get("PATH"))
            if TOOL_PATH["store"]
            else None,
            capture_output=True,
            text=True,
            env=build_env(),
            timeout=COMPILE_TIMEOUT,
        )
        if result.returncode:
            lines = (result.stderr + result.stdout).strip().splitlines()
            diagnostic = next(
                (
                    line
                    for line in lines
                    if any(
                        text in line.lower()
                        for text in (
                            "command not found",
                            "no such file",
                            "error:",
                            "permission denied",
                        )
                    )
                ),
                "\n".join(lines[-3:]),
            )
            raise RuntimeError(f"setup exited {result.returncode}: {diagnostic[-300:]}")
        # lit creates this directory for temporary test files before running
        # a program. Some suite commands also write their own output into it.
        if benchmark.external_build is None:
            (benchmark.run_directory / "Output").mkdir(exist_ok=True)
    for reference in benchmark.verify_inputs:
        if not reference.is_file():
            raise RuntimeError(f"missing benchmark reference: {reference}")
    if benchmark.stdin and not benchmark.stdin.is_file():
        raise RuntimeError(f"missing benchmark input: {benchmark.stdin}")
    return (
        benchmark.reference.read_text(encoding="utf-8", errors="surrogateescape")
        if benchmark.reference
        else None
    )


def report_uncovered(name: str, config: str, uncovered: dict[str, int]) -> None:
    """Name the functions a program entered that BOLT did not count."""
    entered = {
        f: n
        for f, n in uncovered.items()
        if n and f.split("/")[0] not in BOLT_UNCOVERED_CRT
    }
    if entered:
        print(
            f"  {name} [{config}]: BOLT did not count "
            + ", ".join(f"{f} ({n} calls)" for f, n in entered.items()),
            file=sys.stderr,
        )


def run_benchmarks(args: argparse.Namespace) -> None:
    """Build, check, time and profile what `args` selects, and report it,
    with the run's progress in `TRACKER`: status blocks on stderr every
    --status-interval and the events in the work directory's status.jsonl
    (scripts/bench_status.py), closed with a final status however the run
    ends."""
    global TRACKER
    TRACKER = bench_status.Tracker(
        getattr(args, "status_interval", bench_status.DEFAULT_INTERVAL),
        args.build / args.work_name / "status.jsonl",
        quiet=QUIET or getattr(args, "quiet", False),
    )
    previous = set_busy_hook(TRACKER.server_wait)
    TRACKER.start()
    try:
        _run_benchmarks(args)
    finally:
        TRACKER.close()
        set_busy_hook(previous)


def suite_of(benchmark: Benchmark) -> str:
    """The suite a workload counts in for progress: an external suite's
    name, `llvm-test-suite`, or `ll` for a local IR file."""
    if benchmark.external_build is not None:
        return benchmark.name.split("/", 1)[0]
    return "ll" if benchmark.is_ll else "llvm-test-suite"


def run_phase(benchmark: Benchmark, timing: bool) -> str:
    """The progress phase of running `benchmark`: perf timing, or linking
    and checking its output alone."""
    return "timing" if timing and benchmark.timed else "link-check"


def tracked_call[T](
    phase: str, function: Callable[[Benchmark], T], benchmark: Benchmark
) -> T:
    """`function(benchmark)` as a job of `phase`; a string it returns is
    the error that failed it, as the IR and PGO preparations report."""
    with TRACKER.job(phase, benchmark.name, suite=suite_of(benchmark)) as job:
        result = function(benchmark)
        job.failed = isinstance(result, str)
        return result


def _run_benchmarks(args: argparse.Namespace) -> None:
    external_builds = [
        *getattr(args, "external", []),
        *external_flake_builds(getattr(args, "external_flake", [])),
    ]
    selected_external, remaining = select_external(
        external_builds, args.benchmarks, args.code_size
    )
    external_suites = sorted(external_suite(spec)[0] for spec in external_builds)
    external_only = bool(external_builds) and not remaining
    args.benchmarks = remaining
    if not external_only and (
        any(not spec.partition(":")[0].endswith(".ll") for spec in args.benchmarks)
        or not args.benchmarks
    ):
        configure_build_tools(SUITE_TOOLS, args.build)
        require_tools(("cmake", "ninja"), "to build the llvm-test-suite")
        suite_commit = git_version(args.suite)
        global SUITE_BUILD
        SUITE_BUILD = ArtifactStore(args.build).path(
            "suite_build",
            [
                str(args.suite),
                suite_commit,
                tool_version("clang"),
                tool_version("clang++"),
                # Adding Tcl must select a new configuration instead of reusing
                # a CMake cache that recorded TCL_TCLSH-NOTFOUND.
                build_tool("tclsh"),
                "SingleSource/Benchmarks;MultiSource",
            ],
        )
    code_sizes = CODE_SIZES if args.code_size == "all" else (args.code_size or "small",)
    benchmarks = (
        []
        if external_only
        else select(
            args.benchmarks,
            args.suite,
            args.set,
            code_sizes,
            getattr(args, "include_unsuitable", False),
        )
    )
    benchmarks = suitable_benchmarks(
        benchmarks,
        args.suite,
        include_unsuitable=getattr(args, "include_unsuitable", False),
        explicit=bool(args.benchmarks),
    )
    benchmarks += selected_external
    require_setup_tools(benchmarks, args.build)
    if len({b.name for b in benchmarks}) != len(benchmarks):
        fail("benchmark names must be unique; use distinct external NAME= prefixes")
    configs = [parse_config(spec) for spec in (args.config or ["llpc", "llc"])]
    if len({c.label for c in configs}) != len(configs):
        fail("configuration labels must differ; name them with LABEL=...")
    for config in configs:
        if config.kind == "llpc":
            snapshot_compiler(
                config,
                ArtifactStore(args.build),
                args.allow_dirty,
                args.build / args.work_name / "compilers" / config.label,
            )
    if any(config.kind == "gcc" for config in configs):
        configure_gcc(args.build)
    cpu: int | None = None
    pmu = ""
    load = float(Path("/proc/loadavg").read_text(encoding="utf-8").split()[0])
    if load > 1.5 and args.events and not args.no_run:
        print(
            f"warning: load average {load:.1f}; other work skews the timing",
            file=sys.stderr,
        )
    where = "" if args.all_offsets or args.offsets == 1 else " if layout-sensitive"
    info(
        f"{len(benchmarks)} benchmarks, {', '.join(c.label for c in configs)}; "
        f"perf core {args.core if args.cpu is None else args.cpu}, "
        f"{args.offsets} offset(s)"
        f"{where}, "
        f"{args.repeat} run(s) each"
    )

    # The jobs every program has in each configuration; the earlier phases
    # queue theirs when they start.
    timing = bool(args.events) and not args.no_run and any(b.timed for b in benchmarks)
    profiling = bool(args.callgrind) and not args.no_run
    for benchmark in benchmarks:
        TRACKER.add_workloads(suite_of(benchmark), [benchmark.name])
    pairs = [(b, c) for b in benchmarks for c in configs]
    TRACKER.queue("program-build", [(b.name, c.label) for b, c in pairs])
    for benchmark, config in pairs:
        TRACKER.queue(run_phase(benchmark, timing), [(benchmark.name, config.label)])
    if profiling:
        TRACKER.queue("profiling", [(b.name, c.label) for b, c in pairs])

    references: dict[str, str | None] = {}
    setup_errors: dict[str, str] = {}
    for benchmark in benchmarks:
        try:
            references[benchmark.name] = prepare_benchmark(
                benchmark,
                args.build
                / args.work_name
                / "runtime"
                / benchmark_directory(benchmark),
                args.build,
            )
        except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
            setup_errors[benchmark.name] = str(error)

    # The IR files of a benchmark, which every configuration compiles. A
    # setup failure affects only that program and publishes no partial IR set.
    ready = [b for b in benchmarks if b.name not in setup_errors]
    lto = getattr(args, "lto", "off")
    if lto != "off":
        # LTO compiles sources; a local .ll file is already one module.
        unsupported = [b.name for b in ready if b.is_ll]
        if unsupported:
            fail(f"--lto {lto} needs source programs: {', '.join(unsupported)}")
        if any(config.kind == "gcc" for config in configs):
            fail(f"--lto {lto} does not apply to -c gcc")
    pgo = getattr(args, "pgo", "off")
    profiles: dict[str, PgoProfile] = {}
    if pgo != "off":
        if refusal := pgo_refusal(ready, configs):
            fail(refusal)
        trained = prepare_pgo_profiles(
            ready,
            mode=pgo,
            path=getattr(args, "pgo_path", None),
            choice=getattr(args, "pgo_train_input", None),
            suite=args.suite,
            state=args.build,
            work=args.build / args.work_name / "pgo",
            march=args.march,
            # A training builds the program and runs it, in one function
            # whose code is the profile's key: the bound of both.
            jobs=min(args.build_jobs, args.profile_jobs),
            check_determinism=getattr(args, "pgo_check_determinism", False),
            lto=lto,
        )
        for name, profile in trained.items():
            if isinstance(profile, str):
                setup_errors[name] = profile
            else:
                profiles[name] = profile
                trained_with = PGO_TRAINED[profile.train]
                if profile.workloads:
                    trained_with += f" {', '.join(profile.workloads)}"
                info(f"  {name}: {trained_with}")
        ready = [b for b in ready if b.name not in setup_errors]
    try:
        irs = prepare_ir(
            ready,
            args.suite,
            args.build,
            args.march,
            args.build_jobs,
            links=args.build / args.work_name / "ir",
            lto=lto,
            **({"profiles": profiles} if profiles else {}),
        )
    except RuntimeError as error:
        fail(str(error))
    for name, lls in irs.items():
        if isinstance(lls, str):
            setup_errors[name] = lls
    irs.update(setup_errors)
    ir_hashes: dict[str, str] = {}
    for benchmark in benchmarks:
        try:
            lls = irs[benchmark.name]
            if isinstance(lls, str):
                raise RuntimeError(lls)
        except RuntimeError as error:
            irs[benchmark.name] = str(error)
            continue
        irs[benchmark.name] = lls
        TRACKER.add_units(benchmark.name, len(lls))
        text = "".join(ll.read_text(encoding="utf-8") for ll in lls)
        ir_hashes[benchmark.name] = hashlib.sha256(text.encode()).hexdigest()
        # Only the IR itself, not what comments say about it.
        code = "\n".join(
            line for line in text.splitlines() if not line.lstrip().startswith(";")
        )
        if IGNORED_ATTRIBUTES.search(code):
            print(
                f"warning: {benchmark.name}: the IR has attributes llc honors and "
                "our backend ignores (probe-stack); the comparison is not fair",
                file=sys.stderr,
            )

    # Build everything in parallel; running happens one at a time below.
    def build(
        pair: tuple[Benchmark, Config],
    ) -> tuple[list[Path] | None, str, float]:
        benchmark, config = pair
        lls = irs[benchmark.name]
        if isinstance(lls, str):
            TRACKER.skip("program-build", benchmark.name, config.label)
            return None, lls, 0.0
        with TRACKER.job(
            "program-build",
            benchmark.name,
            config=config.label,
            suite=suite_of(benchmark),
        ) as job:
            asms, error, seconds = build_program(benchmark, config, lls)
            job.failed = asms is None
        return asms, error, seconds

    def build_program(
        benchmark: Benchmark, config: Config, lls: list[Path]
    ) -> tuple[list[Path] | None, str, float]:
        start = time.monotonic()
        try:
            if config.kind == "gcc":
                asms = [
                    gcc_assembly(
                        benchmark,
                        config,
                        unit,
                        ll.stem,
                        args.build,
                        args.march,
                        args.work_name,
                    )
                    for unit, ll in zip(benchmark.units, lls, strict=True)
                ]
            else:
                asms = [
                    assembly(benchmark, config, ll, args.build, args.work_name)
                    for ll in lls
                ]
                # The units were compiled before, each once for all the
                # programs that share it.
                start -= unit_seconds(config, lls)
            return asms, "", time.monotonic() - start
        except RuntimeError as error:
            return None, str(error), time.monotonic() - start

    # Every distinct unit once, the largest first: the build of a program
    # compiles its units one after the other.
    missing = distinct_assembly(benchmarks, configs, irs, args.build)
    missing.sort(key=lambda task: -task[1].stat().st_size)
    owners: dict[Path, Benchmark] = {}
    for benchmark in benchmarks:
        lls = irs[benchmark.name]
        if not isinstance(lls, str):
            for ll in lls:
                owners.setdefault(ll, benchmark)
    compile_units(missing, args.build, args.build_jobs, args.remote_jobs, owners)
    with ThreadPoolExecutor(args.build_jobs) as pool:
        built = dict(
            zip(
                ((b.name, c.label) for b, c in pairs),
                pool.map(build, pairs),
                strict=True,
            )
        )

    # Every distinct image once, before the workloads that share it run
    # side by side; measure() then takes it from the cache.
    links = distinct_links(
        [
            (benchmark, asms, config.kind == "gcc")
            for benchmark, config in pairs
            if (asms := built[benchmark.name, config.label][0]) is not None
        ],
        args.build,
    )
    if links:
        info(f"linking {len(links)} distinct programs")
        with ThreadPoolExecutor(args.build_jobs) as pool:
            make = functools.partial(
                link_distinct,
                build=args.build,
                code_padding=(
                    getattr(args, "include_padding", False)
                    if getattr(args, "code_bytes", False)
                    else None
                ),
            )
            list(pool.map(make, links))

    if args.events and not args.no_run:
        for line in (*describe_untimed(benchmarks), *describe_spread(benchmarks)):
            info(line)
    if timing:
        cpu, pmu = pick_cpu(args.core, args.cpu)
        info(describe_perf_cpu(cpu, pmu))
    else:
        info("no perf timing; execution/checks/profiling inherit launch affinity")

    # The configurations of one program one after another: the first
    # output is the reference of the others where the suite has none, and
    # they run in the same directory. Their timing runs after all of them
    # are checked, interleaved, and their jobs last until it ends.
    def run_program(
        benchmark: Benchmark,
    ) -> tuple[list[Result], list[tuple[Result, list[Path], int]]]:
        expected = references.get(benchmark.name)
        results: list[Result] = []
        measured: list[tuple[Result, list[Path], int]] = []
        pending: list[tuple[Result, list[Path]]] = []
        jobs: dict[str, bench_status.Job] = {}
        phase = run_phase(benchmark, timing)
        with contextlib.ExitStack() as stack:
            for config in configs:
                asms, error, seconds = built[benchmark.name, config.label]
                if asms is None:
                    status = "SETUP" if benchmark.name in setup_errors else "BUILD"
                    results.append(Result(benchmark.name, config.label, status, error))
                    TRACKER.skip(phase, benchmark.name, config.label)
                    continue
                job = jobs[config.label] = stack.enter_context(
                    TRACKER.job(
                        phase,
                        benchmark.name,
                        config=config.label,
                        suite=suite_of(benchmark),
                    )
                )
                try:
                    result, output, variants = measure(
                        benchmark, config, asms, expected, args
                    )
                except RunTimeoutError as error:
                    results.append(
                        Result(
                            benchmark.name, config.label, "TIMEOUT", str(error)[:200]
                        )
                    )
                    job.failed = True
                    continue
                except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                    results.append(
                        Result(benchmark.name, config.label, "RUN", str(error)[:200])
                    )
                    job.failed = True
                    continue
                result.compile_seconds = seconds
                if (
                    benchmark.external_build is None
                    and expected is None
                    and output is not None
                    and result.status == "ok"
                ):
                    expected = output
                results.append(result)
                if variants:
                    pending.append((result, variants))
                if result.status == "ok" and output is not None:
                    returncode = int(output.rsplit("exit ", 1)[1])
                    measured.append((result, asms, returncode))
            try:
                time_results(benchmark, pending, args, pmu, cpu)
            except RunTimeoutError as error:
                for result, _variants in pending:
                    result.status = "TIMEOUT"
                    result.detail = str(error)[:200]
            except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                for result, _variants in pending:
                    result.status = "RUN"
                    result.detail = str(error)[:200]
            for result in results:
                if result.config in jobs:
                    jobs[result.config].failed = result.status != "ok"
        measured = [entry for entry in measured if entry[0].status == "ok"]
        return results, measured

    # Timing runs one program at a time. Without it only linking and the
    # output check are left, which programs do side by side, as profiling
    # does below.
    if timing:
        outcomes = [run_program(benchmark) for benchmark in benchmarks]
    else:
        with ThreadPoolExecutor(args.build_jobs) as pool:
            outcomes = list(pool.map(run_program, benchmarks))
    results: list[Result] = []
    # The measured results with their assembly, for instruction profiling.
    profiled: dict[str, list[tuple[Result, list[Path], int]]] = {}
    for benchmark, (program_results, measured) in zip(
        benchmarks, outcomes, strict=True
    ):
        results.extend(program_results)
        if measured:
            profiled[benchmark.name] = measured
        if profiling:
            ran = {result.config for result, _asms, _returncode in measured}
            for config in configs:
                if config.label not in ran:
                    TRACKER.skip("profiling", benchmark.name, config.label)
        if not profiling or not measured:
            TRACKER.workload_done(
                benchmark.name, sum(r.status != "ok" for r in program_results)
            )
    by_benchmark: dict[str, list[Result]] = {}
    for result in results:
        by_benchmark.setdefault(result.benchmark, []).append(result)

    if args.callgrind and not args.no_run:
        by_name = {benchmark.name: benchmark for benchmark in benchmarks}
        profiler = getattr(args, "profiler", "dynamorio")
        setup_error = ""
        if profiler == "dynamorio":
            try:
                dynamorio.setup(args.build)
            except (RuntimeError, OSError, subprocess.SubprocessError) as error:
                setup_error = f"DynamoRIO SETUP; try --profiler callgrind: {error}"

        # The configurations of one program one after another: they run in
        # the same directory, which it may write to.
        def profile(name: str) -> None:
            for result, asms, returncode in profiled[name]:
                with TRACKER.job(
                    "profiling",
                    name,
                    config=result.config,
                    suite=suite_of(by_name[name]),
                ) as job:
                    profile_one(name, result, asms, returncode)
                    job.failed = result.status != "ok"
            TRACKER.workload_done(
                name, sum(r.status != "ok" for r in by_benchmark[name])
            )

        def profile_one(
            name: str, result: Result, asms: list[Path], returncode: int
        ) -> None:
            result.profiler = profiler
            if setup_error:
                result.status, result.detail = "SETUP", setup_error
                return
            try:
                # measure() linked this without padding.
                exe = asms[0].with_suffix("")
                if profiler == "bolt":
                    result.counters["Ir"], uncovered = cached_bolt(
                        by_name[name],
                        exe,
                        asms,
                        args.build,
                        returncode,
                        gcc=by_label[result.config].kind == "gcc",
                    )
                    result.profiles = [{"uncovered": uncovered}]
                    report_uncovered(name, result.config, uncovered)
                    rows = exe.with_name(exe.name + ".instructions.csv").resolve()
                else:
                    collect = (
                        cached_dynamorio
                        if profiler == "dynamorio"
                        else cached_callgrind
                    )
                    result.counters["Ir"] = collect(
                        by_name[name], exe, args.build, returncode
                    )
                    stored = exe.with_name(exe.name + f".{profiler}").resolve()
                    symlink(stored, exe.with_name(exe.name + ".profile"))
                    if stored.read_text(encoding="utf-8", errors="replace").startswith(
                        "{"
                    ):
                        result.profiles = json.loads(
                            stored.read_text(encoding="utf-8")
                        )["profiles"]
                    else:
                        result.profiles = [profile_metadata(stored)]
                if (
                    args.instruction_db
                    or getattr(args, "callgrind_summary", False)
                    or result.code_size
                ):
                    if profiler != "bolt":
                        rows = cached_instruction_rows(stored, exe, args.build)
                    instructions = asm_summary.read_instruction_rows(rows)
                    functions = asm_summary.summarize(instructions)
                    result.instruction_summary = asm_summary.summary_rows(functions)
                    if result.code_size:
                        asm_summary.count_executed(
                            result.code_size,
                            instructions,
                            padding=result.code_padding,
                        )
                    if args.instruction_db:
                        recorded.append(
                            ProfiledProgram(
                                name, by_label[result.config], exe, rows, profiler
                            )
                        )
            except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
                result.status = profiler.upper()
                result.detail = str(error)[:200]
                if profiler == "dynamorio":
                    # The client identifies the rejected process/image and
                    # syscall; long executable paths must not cut those off.
                    result.detail = f"try --profiler callgrind: {error}"

        by_label = {config.label: config for config in configs}
        recorded: list[ProfiledProgram] = []
        with ThreadPoolExecutor(args.profile_jobs) as pool:
            list(pool.map(profile, profiled))
        if args.instruction_db:
            recorded.sort(key=lambda p: (p.benchmark, p.config.label))
            write_instruction_db(
                args.instruction_db,
                recorded,
                shlex.join(sys.argv),
                cpu,
                args.march,
                ir_hashes,
            )
            info(f"{len(recorded)} programs added to {args.instruction_db}")

    untimed = {b.name for b in benchmarks if not b.timed}
    events = args.events if not args.no_run else ()
    if args.callgrind and not args.no_run:
        events = (*events, "Ir")
    pgo_record = pgo_json(pgo, profiles, irs) if pgo != "off" else None
    for result in results:
        result.mode = build_mode(getattr(args, "lto", "off"), pgo_record)
    report(results, configs, events, untimed, top=getattr(args, "summary_top", 10))
    for line in pgo_notes(pgo_record):
        print(line)
    if getattr(args, "callgrind_summary", False):
        for result in results:
            if result.instruction_summary:
                print(
                    f"\n{result.benchmark} [{result.config}] "
                    f"{result.profiler} executed instructions"
                )
                functions = {
                    str(row["function"]): asm_summary.FunctionStats(
                        Counter({key: int(row[key]) for key in asm_summary.CATEGORIES}),
                        fp_function=bool(row["fp_function"]),
                    )
                    for row in result.instruction_summary
                    if row["scope"] == "function"
                }
                print(
                    "\n".join(
                        asm_summary.table(
                            functions,
                            args.summary_top,
                            exact=getattr(args, "exact", False),
                        )
                    )
                )
    if args.html:
        write_html_report(
            args.html,
            results,
            configs,
            events,
            untimed,
            external=external_suites,
            pivoette=pivoette_source(args.inline_pivoette)
            if getattr(args, "inline_pivoette", None)
            else None,
            pgo=pgo_record,
        )
    if args.json:
        write_atomically(
            args.json,
            json.dumps(
                {
                    "command": shlex.join(sys.argv),
                    "cpu": cpu,
                    "cpu_pmu": pmu,
                    "cpu_siblings": siblings(cpu) if cpu is not None else [],
                    "launch_affinity": sorted(os.sched_getaffinity(0)),
                    "timing_controller_affinity": sorted(timing_affinity(cpu)),
                    "march": args.march,
                    "lto": getattr(args, "lto", "off"),
                    **({"pgo": pgo_record} if pgo_record else {}),
                    "tool_path": TOOL_PATH["store"] or "host",
                    "toolchain": {
                        **TOOLCHAIN,
                        "clang": tool_version("clang"),
                        "llc": tool_version("llc"),
                    },
                    **(
                        {"gcc": {"store": GCC["store"], **gcc_version("gcc")}}
                        if GCC["store"]
                        else {}
                    ),
                    "work_directory": str(args.build / args.work_name),
                    "ir_sha256": ir_hashes,
                    "external_suites": external_suites,
                    "configs": [
                        {"label": c.label, "kind": c.kind, "root": str(c.root)}
                        for c in configs
                    ],
                    "results": [asdict(r) for r in results],
                },
                indent=1,
            ),
        )
    if any(
        r.status in ("WRONG", "BUILD", "SETUP", "CALLGRIND", "DYNAMORIO")
        for r in results
    ):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
