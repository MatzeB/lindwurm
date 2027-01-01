# Benchmark harness

`scripts/bench.py --help` describes selection, configurations, cached artifacts
and reports. All runs share one state, the default `~/llparse_bench_state`:
do not pass `--state` for experiments, nor make and delete states per task.
The cache keys cover everything that decides an artifact, so any run reuses
what another made: llc's assembly of the same IR, the measurements of an
executable that another compiler revision linked to the same bytes. A
number that looks stale is a bug of a key, to report and fix
(`--remeasure-perf` measures again meanwhile), not a reason for a fresh
state. Entries need no locks (see "Cache keys"); only fresh perf
measurements take `perf.lock`, and the CMake setup of the test suite its
own. Each run evicts old entries at its end ("Eviction").

`--instruction-db` needs duckdb, from the `bench` dependency group (`uv run
--group bench`), which uv installs into the project's `.venv`; `uv sync`
takes it out again. Outside a Nix shell its library may not find
`libstdc++`; test_bench.py then skips the database test.

Instruction profiling defaults to DynamoRIO, the root flake's `dynamorio`
package, built with Nix. The compilers come from the same flake by default
(see "Toolchain"). `--profiler callgrind` selects Valgrind;
`--profiler bolt` selects BOLT. See "DynamoRIO profiling" below for setup
and process limits.

For instruction counts without cycle timing:

```sh
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py \
  --profile -e '' PROGRAM
```

Use a quiet machine for perf. Instruction counts do not predict the latency
of gathers, masked memory or dependency chains; measure cycles separately.

## Configurations

`llpc` and `llc` compile the same optimized IR: `llpc` with cg_test.py
(`llpc:PATH` from another checkout), `llc` with `llc -O3
-relocation-model=pic`. The flags are part of the assembly's cache key.
`gcc` compiles the program's sources instead, with a pinned GCC (see "GCC").
`--lto thin` or `--lto full` gives both the IR that LLVM's LTO pipeline
makes of the whole program, stopped before code generation, instead of the
per-unit IR (doc/bench_lto.md). `--pgo train` gives both IR that clang
optimized with a profile from a training run of the program, built
instrumented by clang alone, in the same `--lto` mode; `--pgo path:FILE`
uses a given `.profdata`.
Training uses a smaller input where the suite has one, else the measured
one, which the reports flag. PGO is never on by default and implies no
non-PGO baseline (doc/bench_pgo.md).

- llc compiled with `-O2` before 2026-10-28; numbers in older
  `benchmark_log.md` entries are against `llc -O2`. The entry of
  2026-10-28 compares the code size of the two levels.
- There is no `clang` configuration any more, and `-c clang` fails. It ran
  `clang -O3 -S` on the IR, which optimized the optimized IR a second time:
  not a baseline of code generation. The clang columns of earlier log
  entries are that re-optimized IR. clang remains the compiler that makes
  the IR from the sources.

## GCC

`-c gcc` is a third reference next to llpc and llc: GCC 15.3.0, the root
flake's `bench-gcc`, compiles each translation unit from its C or C++
source to assembly. Everything else is as for the other configurations:
the output check, perf, the instruction profilers, `--code-bytes`, the
reports and the instruction database. `gcc@ARG` appends options, as in
`o2=gcc@-O2`.

```sh
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py \
  -e '' --code-bytes -c llpc -c llc -c gcc \
  --external-flake zstd=~/dev/compilerbench/zstd MultiSource/Applications/sqlite3 zstd/test
```

- **Sources.** gcc reads the translation units the IR is made from, with
  the flags they are made with: SUITE_FLAGS (`-O3`, no hardening), the
  `--march`, then each unit's recorded defines, include paths and language
  options. These come from the compilation databases that already describe
  every program: the llvm-test-suite build under the state, an external
  suite's `compile_commands.json`, `benchmarks.toml` for SingleSource. No
  second suite build with `CC=gcc` is needed, the two compilers see the
  same files and macros, and an external suite needs nothing new. Flags
  only clang knows (`CLANG_ONLY_FLAGS`, so far
  `-fno-define-target-os-macros`) are left out. A local `.ll` has no
  sources, and gcc reports BUILD for it.
- **The program.** gcc's output is assembled by gcc, that is the GNU as of
  its wrapper, which it is written for, and linked by the toolchain's
  clang as the other configurations are. The clang of `bench-llvm23` links
  the libgcc and libstdc++ of GCC 15.3.0, the version of bench-gcc, so a
  C++ program links against the runtime its headers came from. Files are
  named as the IR of their units, so a program has the same name in every
  configuration.
- **Defaults that differ.** C units without a `-std` of their own get
  clang's `-std=gnu17` (`GCC_C_STANDARD`): GCC 15 defaults to C23, where
  `int f()` declares a function without parameters, and Dhrystone's K&R
  definitions no longer compile. Otherwise gcc keeps its own defaults:
  for GNU C that includes `-ffp-contract=fast`, where clang contracts
  within an expression only; `gcc@-ffp-contract=on` asks for clang's. gcc puts
  `main` and other code it runs once into `.text.startup`, and the cold
  parts it splits off a function, `FUNCTION.cold`, into `.text.unlikely`.
  The linker places both before `.text`, so `--offsets` padding moves
  neither; profiles and `--code-bytes` list the cold parts as functions of
  their own.
- **Cache keys.** gcc's assembly is keyed per unit by bench-gcc's store path
  and the version gcc prints, the whole command, `--march` and the CPU it
  stands for, the compilers' environment, and the contents of the source and
  of every header gcc reads for it (`gcc -M`), as external IR is: no Git
  checkout is required, and an edit anywhere invalidates the unit. The JSON
  results record the store path, gcc's path and version.
- **Building it.** bench-gcc is built once per `--state` like the pinned
  toolchains, under `STATE/toolchains/bench-gcc-HASH`, offline afterwards.
  It is the same for every `--toolchain`; with `--toolchain path` the
  program is still linked by the clang on PATH.

## Toolchain

`--toolchain` says where clang, clang++, llc and objdump come from, for the
IR, linking, the `llc` configuration and the disassembly; it does not change
llpc, DynamoRIO or perf.

- `llvm23` (the default) and `llvm21`: the root flake's packages
  `bench-llvm23` (LLVM 23.1.0, the release of the TableGen tables) and
  `bench-llvm21` (21.1.8), each clang and clang++ with Nix's wrapper, which
  brings binutils' objdump and ld, llc and opt, from the nixpkgs revision
  `flake.lock` pins for the tables.
- `path`: the compilers on PATH, with the shell's environment as it is,
  which is how every run went before 2026-10-29.
- `path:DIR`: the compilers in DIR, handled like a pinned toolchain.

| Flake output | Built by | What |
|---|---|---|
| `packages.tablegen` (also `default`, `x86-tables`) | `make generated` | TableGen dump of X86.td (x86/llvmtables/README) |
| `packages.bench-llvm21`, `bench-llvm23` | bench.py `--toolchain` | clang, clang++, llc, opt, objdump |
| `packages.bench-gcc` | bench.py `-c gcc` | GCC 15.3.0, gcc and g++ with binutils |
| `packages.bench-path` | bench.py, unless `--host-path` | the `PATH` of every process it starts (see "PATH") |
| `packages.bench-build-tools` | `nix develop .#bench`, bench.py `--host-path` when `PATH` lacks one | CMake, Ninja and tclsh, which build the llvm-test-suite |
| `packages.bench-make` | bench.py `--host-path` when `PATH` lacks `make` | GNU Make, for writable external builds with Makefiles |
| `packages.dynamorio` | bench.py's DynamoRIO profiler | runtime and client (tools/dynamorio) |
| `packages.bolt` | bench.py `--profiler bolt` without `LLVM_BOLT` or `--host-path` | `llvm-bolt` |
| `apps.dynamorio` | `nix run .#dynamorio -- ...` | the pinned `drrun` |
| `devShells.bench` | `nix develop .#bench` | bench-llvm23 and bench-build-tools on PATH, for bench.py, llc, `bench_diff.py compile` or `simpllc.sh` by hand |
| `devShells.dynamorio` | `nix develop .#dynamorio` | DynamoRIO's SDK, CMake, Valgrind, for the client |

`make generated` builds only the tables, bench.py only the compilers, GCC,
DynamoRIO, bolt and its `PATH`. All of them come from one `flake.lock`: `nixpkgs` (unstable) for
the tables and compilers, GCC included, `nixpkgs-dynamorio` (26.05) for DynamoRIO, which
keeps the revision of its first build, so its store path and client, which
profile keys hash, stay what they were.

bench.py needs no `nix develop`: from a plain shell, even `env -i` with
only the system's `PATH`, the root flake supplies the compilers and every
tool it runs but perf, git and nix ("PATH" below).

- **Not in the toolchain packages.** The toolchain's directory goes on the
  compilers' `PATH`, which IR keys hash, so a tool added to bench-llvm23
  would change every key; the other tools are in bench-path, after it.
- **Keys.** The suite build's key holds the path of tclsh, because the
  configuration records it. IR keys hash the whole `PATH` of the
  compilers' environment, which is made of store paths alone, the same on
  every machine with the same `flake.lock`; the assembly and everything
  after are keyed by the IR's contents.
- **Environment variables.** None is required. The suite is
  `$LLVM_TEST_SUITE`, else `~/dev/llvm-test-suite`, and the state
  `~/llparse_bench_state`, both under `HOME`.

bench.py builds a package once per `--state`: the link
`STATE/toolchains/PACKAGE-HASH` names the store path and keeps it from Nix's
garbage collector, and the hash covers `flake.nix`, `flake.lock` and, for
DynamoRIO, `tools/dynamorio`. While the link resolves, a run starts no Nix
and needs no network; without Nix or the network a first build fails with a
message, and `--toolchain path` still works. The pinned toolchain goes first
on PATH, and the variables a Nix shell sets for its own compiler wrappers
(`NIX_CFLAGS_COMPILE`, `NIX_LDFLAGS`, the role markers) are dropped, so the
shell does not change what the pinned clang compiles; hardening stays off
(`NIX_HARDENING_ENABLE` empty, `NIX_ENFORCE_NO_NATIVE=0`). The JSON results
name the toolchain, its store path and the path and version of clang and
llc; the IR and assembly keys hash the compilers' identity and PATH, so
the toolchains never share them.

All `benchmark_log.md` entries before 2026-10-29 are against LLVM 21.1.8
from the dev shell's PATH, with llc at `-O2` before 2026-10-28; from then
on bench.py defaults to LLVM 23.1.0. `--toolchain llvm21` makes the IR of
those entries again: for sqlite3 and `fib2` its SHA-256 equals that of the
dev shell's clang 21.1.8. An update of `nixpkgs` in `flake.lock` may move
the releases of both toolchains.

## PATH

Every process bench.py starts finds its tools on a `PATH` of store paths
alone (`configure_path()`): the compilers', the build tools', the steps
that set up a program's inputs, the wrappers that run it and the checks of
its output. A run is then the same on any machine with Nix and the same
`flake.lock`, whatever the shell has, and its keys are too.

- **The package.** `bench-path`, a package of the root flake built once per
  state like the toolchains, holds the shell (`sh`, bash), coreutils,
  diffutils, findutils, grep, sed, awk, tar and the compressors (gzip,
  bzip2, xz, zstd), util-linux (`prlimit`, `taskset`, `setarch`), GNU Make,
  CMake, Ninja, Tcl and Valgrind. A run fails before any work, naming the
  tools, when the package lacks one it needs (`PATH_TOOLS`).
- **Compilers and build tools.** Their environment is built from scratch:
  `PATH` is the toolchain's `bin`, then bench-path's; of the shell only
  `TMPDIR` and the `PYTHON*` and `LLVM_*` variables pass, which the
  assembly keys of llpc and llc hash; hardening stays off, and
  `NIX_STORE` names the store bench-path is in, as in a Nix build: Nix's
  linker wrapper gives a program a RUNPATH entry for each library
  directory below it, and for every directory without it, Debian's
  `/lib/x86_64-linux-gnu` included. Nothing else of the shell reaches
  them: `CPATH`, `LD_LIBRARY_PATH`, the Nix wrapper variables of a dev
  shell. The setup steps run under bench-path's `sh` rather than the
  host's `/bin/sh`.
- **Benchmarks.** `PATH` is bench-path's `bin`, with `HOME=/dev/null` and
  `TZ=UTC` ("Environment" under "What each key covers").
- **Host tools.** Three stay the shell's and run in its environment, found
  on its `PATH` and called by their paths, so they need not be on the
  programs' `PATH`: perf, whose events and counters have to suit the
  running kernel (a host's perf comes with its kernel, Nix's perf with
  another release), whose path and version key the perf entries; git,
  which reads the checkouts; and nix, which builds the flakes. Neither of
  the last two leaves a trace in an artifact.
- **llvm-bolt** comes from the flake's `bolt` for `--profiler bolt`, unless
  `LLVM_BOLT` names one. DynamoRIO is the flake's already.
- **`--host-path`** keeps the shell's `PATH` and environment for
  everything, as runs did before 2026-11-13: for a machine without Nix or
  where the flake cannot be built. `--toolchain path`, the shell's
  compilers, implies it. bench.py then takes CMake, Ninja, tclsh and Make
  from the shell, else from `bench-build-tools` and `bench-make`, and stops
  before any work when the shell lacks one of `prlimit`, perf and
  `taskset` (timing), `valgrind` (`--profiler callgrind`) or `setarch`
  (`--pgo train`).
- **What stays the host's either way.** The kernel, and the library
  directories the clang driver searches after the store's on a
  distribution with a multiarch layout (`/lib/x86_64-linux-gnu` on
  Debian); the programs' loader, C library and RUNPATH are the store's.
  The Python of llpc is the checkout's `.venv`, which its keys name.

The JSON results record bench-path's store path as `tool_path`, or `host`.
Since the IR and runtime keys hash `PATH`, the first run with the flake's
`PATH`, and the first with `--host-path` after it, make their IR and run
the programs again; the IR is the same, so the assembly is reused.

## LLVM workload selection

The default sets, including `--code-size all`, require membership in upstream
`TEST_SUITE_BENCHMARKING_ONLY`. The harness configures a companion CMake build
with that option enabled and reads its compilation database and generated
`.test` inventory. This follows the checked-out suite's conditional targets;
there is no copied exclusion list in the driver. SingleSource argument variants
inherit their source's membership; MultiSource membership is per executable,
not merely per directory. The companion build needs CMake, Ninja and the suite's
configuration dependencies on first use; it does not build benchmark programs.
The ordinary build keeps the option disabled so excluded programs remain
available for coverage investigations.

`skipped` reasons in `scripts/benchmarks.toml` additionally mark unsuitable
workloads that upstream still includes. Naming an excluded LLVM workload
reports its reason and asks for `--include-unsuitable`; that flag also admits
skipped entries when running an unnamed set. For example:

```sh
python scripts/bench.py --code-size all --no-run -c llpc
python scripts/bench.py --include-unsuitable Shootout/hello.c -c llc
```

The opt-in is for coverage/debugging, not comparable benchmark measurements.
External suites keep their own `.test`/TOML selection contract, and local LLVM
IR files are unaffected.

A SingleSource entry without `suite_settings` compiles its source with
SUITE_FLAGS, not with the flags the suite's CMakeLists add, so its `flags`
carry those the program needs: `-std=gnu17` where the suite sets
`C_STANDARD 17`, and for `Shootout/methcall.c`
`-Wno-error=incompatible-pointer-types`, which the suite's Shootout
directory adds because clang 23 rejects the program's passing of a derived
struct's pointer for its base's. The flag only demotes the error to a
warning, which `-w` silences; it does not change the generated code.

The following previously selected programs are excluded by the upstream
option. Their common reason is upstream's benchmarking-only policy, rather
than a new inference about each program's runtime:

| Suite group | Excluded programs |
| --- | --- |
| SingleSource McGill | exptree |
| SingleSource Stanford | IntMM |
| SingleSource Shootout | hello |
| SingleSource Shootout-C++ | hello, reversefile, spellcheck, sumcol, wc (including its generated-input variant), wordfreq |
| SingleSource Polybench linear algebra | blas/gemm, kernels/2mm, kernels/3mm |
| MultiSource Applications | Burg, lemon, treecc |
| MultiSource McCat | trie |
| MultiSource MiBench | office-ispell, office-stringsearch, security-blowfish, telecomm-adpcm |
| MultiSource Prolangs-C | TimberWolfMC, allroots, archie-client, assembler, cdecl, compiler, fixoutput, football, loader, plot2fig, simulator, unix-smail, unix-tbl |
| MultiSource Prolangs-C++ | NP, deriv1, deriv2, family, fsm, garage, objects, office, shapes, trees, vcirc |

Upstream also gates SingleSource UnitTests/Regression and MultiSource UnitTests;
these were already outside our catalog. Its External smoke/sollve/HeCBench and
MicroBenchmarks exclusions are outside the directories this harness configures.

Membership filtering does not imply that the catalog covers every root-suite
test. The root configuration also includes Halide bitcode programs and Google
Benchmark drivers in MicroBenchmarks. The latter normally calibrate iteration
counts to elapsed time and need a separate fixed-iteration correctness
collection before they can join this harness's fixed-work defaults. A
`--benchmark_dry_run=true` check exercises a different command and can have
only an exit-status oracle; it is not interchangeable with the calibrated
workload or a committed output check.

The catalog can also retain inventory-only exclusions under `Bitcode/` and
`MicroBenchmarks/`, using ordinary `[[benchmark]]` entries with `skipped`
reasons. Those directories are not configured by the normal harness. An
explicit opt-in reports the reason as a SETUP failure before compilation;
it does not enable unsupported inputs. The current Bitcode records state
`bitcode input is not supported`; the affected Google Benchmark targets
record that the inline asm `=*r|m` constraint is future work.

For a coverage audit, configure the suite root without `TEST_SUITE_SUBDIRS`,
enable `TEST_SUITE_BENCHMARKING_ONLY`, build `build-litsupport`, then use
`lit --show-tests` on the build directory. Distinguish benchmark targets from
the tools' own self-tests, and record optional datasets, language/toolchain
support and conditional exclusions. Compare program targets separately from
our argument variants. The dated coverage audit in `benchmark_log.md` gives
the complete missing-target list, diagnostic checks and their limitations.

The additional TOML exclusions are:

| Workload | Reason |
| --- | --- |
| RSBench, SimpleMOC | `time(NULL)` seeds inputs/sampling or tracking/solver work; configurations do not execute fixed work. |
| 7zip benchmark mode | Host-dependent thread/dictionary defaults and elapsed-time calibration; its output is a performance report with only an exit-status check. |
| Misc/flops | Calibrates loop counts to elapsed time, changing the work with compiler speed. |
| Misc/lowercase, Shootout and Shootout-C++ nestedloop/objinst | Clang eliminates the intended work; the remaining program mostly starts up and prints. |

Existing skip reasons for the large strcat variants and generated-input sumcol
remain: library/input overhead dominates their useful compiler comparison.
`untimed = "why"` alone still means build/check and optional instruction profiling,
without perf timing. In particular, gesummv, hbd and employ remain short-workload
review candidates, not automatic exclusions: they still perform real work.

### Why a program is not timed

An entry of `scripts/benchmarks.toml` is timed unless it gives a reason,
`untimed = "why"`; there is no marker without one. A run that asks for
timing prints the reasons of the programs it does not time, by name where
a reason has few programs and as a count otherwise (`describe_untimed()`).
The reasons in use:

- too short: the fixed size runs for well under a billion cycles, or under
  200 million with llc for the first MultiSource set; where a program takes
  a size, a larger variant is timed and the default kept as a check;
- most of its cycles in libm or libc, with the share where it was measured;
- input it is not given, or only start-up and output left after clang
  folded the work away;
- `not measured: runtime and layout sensitivity unknown`, for the entries
  that the inventories of 2026-10-04, -17 and -18 added in bulk and only
  checked. This is no finding about the program. Measuring one, its
  runtime, its spread between runs and over four code offsets, either
  removes the reason or replaces it by one of those above.

`timed = false`, which said the same without a reason, is an error in the
catalog. The metadata of external suites may still carry it, since a suite
can be older than the harness; it then reads as a reason that says so.
`untimed = false` states that an entry is timed, for a `bench.toml` that
overrides a workload's own `BENCH:` line.

A timed entry may carry `spread = "what and why"`: its cycles vary between
runs of one binary, by how much and from what. A timing run prints the
note, so that a difference inside that spread is read as such. It says
nothing about code position, which is `layout_sensitive`; paq8p has the
first: its tables are eight times the last-level cache, a fifth of its
cycles wait for memory, and the wait differs from run to run
(doc/benchmark_log.md, 2026-11-15).
XSBench remains eligible because its CMake `VERIFICATION` define selects a
fixed seed. The suite replaces nbench's stopwatch with constants and uses fixed
iteration counts; its original calibration comments do not describe timed work.
Duration or a low main-image instruction count alone does not establish that a
workload is useless; no arbitrary threshold silently removes programs.

The upstream option is not a general ban on filesystem or process operations.
Deterministic file writers such as JPEG, ALAC, JM and sqlite3 remain eligible
and run in private writable data snapshots. PAQ8p's fork compresses in a child,
waits, then decompresses/checks in the parent: this is fixed work covered by the
profiler's fork counting policy. The unix-smail shell/mail pipeline is excluded
upstream. Dormant interpreter facilities (such as siod's exec operations) do not
by themselves disqualify a fixed input that never invokes them. A profiler's
process-policy rejection still fails explicitly; eligibility is not a promise
that every tool supports every workload.

Selection sizes and review measurements belong in `doc/benchmark_log.md`.

## External suites

The external suites `zstd`, `zlib`, `bzip2`, `xz`, `openssl`, `cpython`,
`dcperf/folly`, `dcperf/lz4_snappy`, `jemalloc`, `imagecodecs`,
`noncommercial/doom` and `noncommercial/quake2`, directories
of the one
repository `~/dev/compilerbench`, are
**not part of default or full benchmark rounds**. Run them only when the user
explicitly asks for that suite. The examples below describe opt-in commands, not an
automatic extension of the default selection.

`--external-flake [SUITE=]DIR[#PACKAGE]` (repeatable) builds a local locked
suite flake and consumes its output as a prepared external build directory.
PACKAGE defaults to `benchmark`; SUITE supplies the benchmark-name prefix:

```sh
python scripts/bench.py --external-flake zstd=/path/to/compilerbench/zstd --no-run -c llc
python scripts/bench.py --external-flake spec=/path/to/spec#benchmark train
```

A suite has `flake.nix` and a committed `flake.lock`, normally pinning stable
nixpkgs 26.05. The recommended package layout separates what to compile from
what to run:

| Flake output | Contents and dependencies |
| --- | --- |
| `packages.<system>.sources` | Sources, headers, generated headers and `compile_commands.json`; source paths and flags refer to store paths, never `/build` sandbox paths. |
| `packages.<system>.workload` | `.test` files, input data, committed/fetched references and optional `bench.toml`; independent of compilers, sources packages and compiled executables. |
| `packages.<system>.benchmark` | `symlinkJoin` or equivalent of sources and workload, with the build-directory layout below. |
| `packages.<system>.default` | Alias of `benchmark`. |
| `devShells.<system>.default` | Pinned tools for debugging and deliberate reference regeneration. |

Fetch third-party sources/data with pinned hashes (`fetchFromGitHub`, `fetchurl`
or `fetchzip`), or use files from the suite repository. Large datasets such as
Silesia belong in a separate fixed-output fetch derivation referenced by the
workload, independent of compiler variants; do not commit mixed-license data.
References absent from fetched inputs must be committed separately. Never
produce reference outputs in a derivation that compiles and runs the tested
program: that would make the oracle follow the compiler under comparison.
Suite documentation should give a deliberate regeneration command, for example
`nix develop -c ./scripts/regen-references`, using its pinned Clang and
cross-checking with GCC before updating the committed files.

The derivations complete native preparation at build time. Install phases
rewrite compilation-database paths to `$out` or other store paths, and retain
all referenced sources, headers, inputs and references. No Ninja invocation,
configuration or write to the result may be needed later. RUN names the program
symbolically as `%S/PROGRAM`, never a built executable's store path or hash;
the harness binds it to each configuration and padding variant that it builds.

The harness invokes `nix --extra-experimental-features 'nix-command flakes'
build --no-link --print-out-paths --no-write-lock-file --no-update-lock-file
path:ABSOLUTE_DIR#PACKAGE`. Explicit `path:` references also work for suites
nested inside a larger Git repository. Lock files are required and are not
updated. The selected package must return one output directory. Nix evaluation
or build failures terminate discovery with a `SETUP external flake` diagnostic
and the tail of Nix's error; missing Nix also reports SETUP, without a traceback.
No benchmark results are available when discovery itself fails.

Only the joined output is consumed. Compilation databases and workload trees
may be symlinks into other derivations, including relative directory symlinks.
Read-only builds skip native preparation and lock creation, even if they retain
`build.ninja` for link metadata. Runtime data is copied once per selected
workload, shared across its configurations/offsets, with symlinks followed and
private files/directories made writable. `Output/` is created only privately;
reference snapshots remain outside that writable runtime directory. Store inputs
are never modified. The full canonical joined store path, including its hash,
is part of IR and runtime cache identity, in addition to content hashing.

`test/bench_external/flake.nix` is a small working split example. Its sources
package contains hand-written LLVM IR; its compiler-independent workload uses
a committed text oracle. The joined output deliberately uses a relative
workload-directory symlink and read-only input files. Run it with
`--external-flake hello=test/bench_external --no-run -c llc`. Its integration
test skips when Nix or the required downloads are unavailable.

`--external [NAME=]BUILD_DIR` remains available for already configured CMake
builds and manually realized store outputs. It does not configure suites or
require llvm-test-suite helpers. For manual development, use the suite shell:

```sh
nix develop /path/to/suite
cmake -G Ninja -S /path/to/suite -B /path/to/build \
  -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
python scripts/bench.py --external example=/path/to/build --no-run -c llc
```

Configure after fetching any suite data. Compiler paths and include directories
in the compilation database may point into `/nix/store`. The harness recognizes
compiler basenames (`clang`, `clang++`, `gcc`, `g++`, `cc`, `c++`, optionally with
a numeric version suffix), but produces benchmark IR with its own `clang` or
`clang++` using the recorded defines, includes and language flags. As with LLVM
suites, its `SUITE_FLAGS` and `--march` replace recorded optimization levels.
Only compiler options compatible with that Clang are supported.

The build-directory contract is:

```text
BUILD/
  compile_commands.json
  build.ninja                 # optional: link libraries and native preparation
  bench.toml                  # optional: workload metadata, described below
  program/
    CMakeFiles/program.dir/    # object paths recorded in compile_commands.json
    program                   # logical RUN name; native executable not required
    test.test                 # workloads may share the same executable
    train.test
    input/                    # runtime data, including symlinks to source data
    reference.out
```

Every `.test` below BUILD defines one workload. Its RUN executable identifies
the target and its `CMakeFiles/TARGET.dir` translation units. If CMake's
`RUNTIME_OUTPUT_DIRECTORY` moves the executable, its uniquely named object
group is found elsewhere in the compilation database. A `target` metadata
override can identify a differently named CMake target. All code to be compared must
be directly in that executable target: native helper libraries are linked as
recorded, not recompiled. `compile_commands.json` accepts `command` or
`arguments`, absolute or directory-relative source/object paths, and infers
`output` from `-o` when absent. Relative `directory` is relative to BUILD.
With Ninja, libraries come from `LINK_LIBRARIES`; paths are relative to BUILD.
With no Ninja file, only the default system libraries are linked. Custom
link scripts, response files and arbitrary link flags are outside this contract.

For a writable development build with `build.ninja` or `Makefile`,
`cmake --build BUILD --target TARGET` runs under a build-local lock before
preparing inputs, including native build dependencies and POST_BUILD data
commands. Read-only prepared outputs skip this step. Otherwise the build must
already contain all required inputs. Multiple workloads for one
target share one IR artifact. A minimal prepared example, needing no native
build, is `test/bench_external`: its database directly names LLVM IR. Run it
with `--external hello=test/bench_external --no-run -c llc`.

Names are `NAME/path/to/test` (relative `.test` path, suffix removed). Omitted
NAME becomes `BUILD-basename-PATHHASH`; equally named build directories remain
distinct. Explicit prefixes must be unique and contain letters, digits, dots,
underscores or hyphens, starting with a letter or digit. Work directories also
include a hash of the full name and build path, avoiding slash/underscore
collisions. With `--external` or `--external-flake` and no positional names,
all unskipped external workloads run; the default LLVM set is not added. An
explicit `--code-size` filters this default selection. Positional full names, final components or
substrings select workloads, including skipped ones; unmatched names use the
existing LLVM/`.ll` selection. Without either external option, defaults are
unchanged.

### Test grammar and verification

Tests contain blank lines, whole-line `#` comments, exactly one `RUN:`, and
optional verification: `VERIFY:` commands or the standalone
`VERIFY-EXIT-STATUS` marker.
Optional `BENCH:` metadata lines are described below. Command tokens use
shell quoting, but commands are executed as argument lists. RUN has exactly
this shape:

```text
RUN: cd %S[/SUBDIRECTORY] ; %S/PROGRAM ARG... [< INPUT]
```

`%S` is the `.test` file's directory. The working directory must be inside it.
INPUT and relative verification paths are relative to the RUN working directory.
Keep runtime input files under that working directory; they are copied privately,
following file and directory symlinks, before executing any configuration.
Programs may write there. Absolute `%S` paths into that directory, including
stdin and compared output files, are remapped to the private copy. Quoted
arguments are supported; pipes, environment assignments, output redirection,
compound RUN commands and other lit substitutions are not. Use program arguments
to request output files, or `%o` to check captured output.

Accepted VERIFY forms (the tool may also be an absolute path):

```text
VERIFY: diff [--strip-trailing-cr] REFERENCE OUTPUT
VERIFY: fpcmp [-r RELATIVE_TOLERANCE] [-a ABSOLUTE_TOLERANCE] REFERENCE OUTPUT
VERIFY: zstd -d -f -q -o %t REFERENCE.zst
VERIFY: diff %t OUTPUT
```

`fpcmp-target` is also accepted; `%b/fpcmp-target` resolves to
`BUILD/tools/fpcmp-target`. Only suites that use it need to provide it.
`%o` is the combined stdout and stderr **without** an `exit N` trailer.
For stdout checks, either `REFERENCE %o` or `%o REFERENCE` is accepted.
For a program-written file, OUTPUT must be a path inside the RUN directory
and the reference comes first. Compared output files are removed before each
correctness run, so a previous configuration cannot supply a missing output.
`%t` names a private temporary decompression output. Decompression must precede
its comparison, and a VERIFY sequence must contain at least one comparison.
There is no implicit behavior based on a `.zst` suffix. References may be
absolute paths outside BUILD; preparation validates and snapshots them too.

Every external program must exit zero, independently of its output. Failed
comparisons report `WRONG`. Missing references or input files report `SETUP`;
unsupported syntax is an error. A self-checking program declares that exit
status zero is its entire correctness check with a standalone line:

```text
RUN: cd %S ; %S/SELF_CHECKING_PROGRAM
VERIFY-EXIT-STATUS
```

The marker has no colon or arguments, may appear once, and cannot accompany
`VERIFY:` commands. It ignores program output and emits no missing-verification
warning. A test with neither form still emits
`no VERIFY; checking exit status 0 only`, and requires exit status zero.
External suites never adopt the first configuration's output as
an implicit reference, and there is no opt-in fallback. Existing LLVM suite
output conventions, including their exit trailers and output hashes, stay intact.

### Optional metadata and cache identity

Workload metadata may live beside RUN and verification in the `.test` file.
Each `BENCH:` line contains a TOML assignment; the lines form one TOML
document, so duplicate keys are errors. For example:

```text
BENCH: untimed = "test input: too short to time"
RUN: cd %S ; %S/SELF_CHECKING_PROGRAM
VERIFY-EXIT-STATUS
```

A workload may set explicit program environment overrides, for example:

```text
BENCH: environment = { PYTHONHASHSEED = "0", PYTHONHOME = "%S/runtime" }
```

Names must be valid environment variable names and values strings without NUL.
These overrides reach native checks, timing and all profilers; they do not
change the compiler or verification-tool environment. In external tests `%S`
expands to the test directory. An absolute path value within the RUN directory
follows its private copy; other strings are literal (use relative paths for
search-path lists). Runtime cache keys include the overrides, with private paths
normalized to their suite origin. Workloads without overrides retain their
existing environment and cache identity. The same table is optional in
`benchmarks.toml`; no metadata file is required for an external suite.

For a workload selected only when named, use
`BENCH: skipped = "large input: run explicitly"`. No run-type or size policy
is inferred from filenames. `BUILD/bench.toml` remains an optional sparse
override file; its keys take precedence over the same keys in BENCH lines:

```toml
[[benchmark]]
path = "program/test.test"
untimed = "test input: too short to time"

[[benchmark]]
path = "program/train.test"
profile_processes = true
layout_sensitive = false

[[benchmark]]
path = "program/ref.test"
skipped = "run explicitly when the large input is wanted"
```

Defaults are timed (no `untimed` reason), unknown layout sensitivity (counts as moving),
`code_size = "medium"`, `profile_processes = false`, no skip. Both metadata
forms use `ENTRY_KEYS` and the same value validation. The optional file uses the
same `[[benchmark]]` shape as `benchmarks.toml`;
unknown keys, invalid values, duplicate paths and nonexistent `.test` paths
are rejected. `untimed`, `spread`, `skipped`, `layout_sensitive`, `code_size`,
`profile_processes`, `target` and `pgo_train` (the training workload of
`--pgo`, doc/bench_pgo.md) are supported. `args`, `stdin`, `flags`, and
`suite_settings` are rejected for external entries: RUN and CMake already
provide that information. A suite may copy/generate `bench.toml` during CMake
configuration. `path` is only allowed in that file; a BENCH line cannot rename
its workload. Both layers are validated before merging, so an override cannot
hide invalid metadata. These settings exist because whether a workload is
long enough to time, is sensitive to code layout, or needs the process profiler
cannot be reliably inferred from CMake or a command line. BENCH lines keep
suite-owned defaults with the workload; the optional file can tune an existing
build without editing each test.

External IR keys include the canonical build directory, source and transitive
header contents (Clang dependency discovery), compiler identity, flags and
CPU selection. They do not require Git or depend on ignored files being tracked.
Runtime keys contain the build identity and a snapshot of private input contents,
including data reached through symlinks. A source/header/data edit invalidates
the relevant artifact; generated output cannot alter the original input key.
Separate builds with identical program names do not alias runtime artifacts.
Runtime copies can be large; symlinks are followed deliberately so programs
cannot overwrite the suite's original data.

### zstd on the Silesia and Canterbury corpora

`~/dev/compilerbench/zstd` (its README has the details) is a suite in this
layout: zstd 1.5.7's `lib/common`, `lib/compress` and `lib/decompress` compiled
into one executable with a small C driver, without assembly
(`ZSTD_DISABLE_ASM`), threads, legacy formats or the dictionary builder. The
flake fetches zstd and zlib-ng's corpora collection by hash: Silesia, whose
files come under mixed licenses and are never committed, and Canterbury's large
corpus (text and DNA). `--external-flake zstd=~/dev/compilerbench/zstd` runs
four workloads, each over all fifteen files or their first bytes, all timed:

| Workload | What it does |
| --- | --- |
| `zstd/test` | Levels 1, 3, 9 and 19 of 128 KiB prefixes. |
| `zstd/train` | Levels 1, 3 and 9 of 2 MiB prefixes, level 19 of 256 KiB prefixes. |
| `zstd/ref` | Levels 1 and 3 of the whole corpora, level 9 of 4 MiB prefixes, level 19 of 512 KiB prefixes. |
| `zstd/decompress` | Level 1 of the whole corpora, each frame decompressed twenty times. |

The driver compresses through the streaming API as the zstd command line
does, decompresses one-shot and by streaming, checks the round trip, and
prints only sizes and XXH64 checksums of the frames and the decompressed
data. For a given zstd version and level these are fixed, so the committed
references are compared with `diff`; any wrong byte of a frame shows. The
references were made in the suite's dev shell with clang and agree with a
gcc build and, frame by frame, with the zstd command line built from the
same source (`scripts/regen-references` there).

With bench.py's default `-march=native` on a BMI2 machine, zstd uses BMI2
(`bzhi`, `lzcnt`, `tzcnt`) throughout. Without BMI2 at compile time
(`--march ''`) it compiles BMI2 variants of its hot Huffman and entropy
functions with `target` attributes instead and chooses them by `cpuid` at
run time (`DYNAMIC_BMI2`), so both compile options run BMI2 code on such a
machine, through different code. llc uses GFNI where the CPU has it.
DynamoRIO supports that code on capable hardware. For explicit
`--profiler callgrind` runs, Valgrind may lack those instructions;
`--march x86-64-v3` gives both compilers code it can count. Options after the CPU
reach the compilers on their own: `--march "haswell -mtune=znver4"` builds
with `-march=haswell -mtune=znver4`. `--cflags="-ffast-math -ffp-contract=fast"` adds
further options to every compiler command, and its IR and code are cached
apart from builds without them.

### zlib on the shared compression corpora

`~/dev/compilerbench/zlib` is a separate suite with the same split-flake
contract and the same restored, checksum-verified Silesia/Canterbury corpus
derivation as `compilerbench/zstd`. Its README records source commits, fetch
hashes and licenses. The `sources` package supplies zlib's portable C
implementation, the driver and compile commands; bench.py compiles them
together. `workload` contains committed references and corpus links. There is no
`bench.toml`, so every workload uses the timed external defaults.

`--external-flake zlib=~/dev/compilerbench/zlib` exposes `fast`, `slow`,
`strategies` and `inflate`. They cover levels 1/6/9,
default/filtered/Huffman-only/RLE strategies, raw/zlib/gzip wrappers, and both
whole-buffer and small-chunk streaming inflate. Every decode is compared byte
for byte; output contains only sizes, XXH64 checksums and status. References are
regenerated deliberately with `nix develop -c scripts/regen-references`, with
clang/GCC agreement and independent frame hash/decoder checks. For counts
without timing, use `-c llpc -c llc -e '' --code-bytes --profile-summary`.

The gzip wrapper here belongs to zlib. GNU gzip is a different program and
code base, and would need its own separately requested suite.

### bzip2 on the shared compression corpora

`~/dev/compilerbench/bzip2` is a separate split-flake suite using the same
verified Silesia/Canterbury corpus derivation and restoration as zstd and zlib.
Its README records the Sourceware stable release tag, peeled commit, fetch hash
and licenses. The compiled target contains the portable libbz2 sources and
driver; workload references are independent of compiled variants.

`--external-flake bzip2=~/dev/compilerbench/bzip2` exposes `blocks`, `low-work`
and `decode`. They cover block sizes 1/5/9, default and low sorting work
factors, normal and small-memory decoding (the CLI's `-s` path), and
full/small-buffer streaming. Every decode is checked byte for byte, with
deterministic sizes and XXH64 output. There is no `bench.toml`; all workloads
use timed defaults. References are regenerated only by
`nix develop -c scripts/regen-references`, with clang/GCC agreement and
independent Python bz2, bzip2 CLI and hash checks. For instruction counts
without timing, use `-c llpc -c llc -e '' --code-bytes --profile-summary`.

### xz / LZMA on the shared compression corpora

`~/dev/compilerbench/xz` is a separate split-flake suite using the same verified
Silesia/Canterbury corpus derivation as the other compression suites.
It pins a maintained xz Git release tag by commit and hash, uses CMake on
the Git tree, and never uses release tarball assets. Its README explains
the source provenance relative to the backdoored tarballs and lists licenses.

`--external-flake xz=~/dev/compilerbench/xz` exposes `fast`, `normal`,
`containers`, `filters-checks` and `decode`: LZMA2 presets including extreme,
alone/raw LZMA1, x86 BCJ and delta chains, CRC32/CRC64/SHA256, and full/one-shot
plus small-buffer decoding. Threading is disabled. Generic table CRCs and
internal SHA256 are pinned; production CLMUL checksum acceleration is outside
this comparison. The range coder remains part of the compiled library code. The
main package pins upstream's portable-C range decoder. The optional
`#benchmark-native-range` retains the default x86 inline assembly, with
early-clobber outputs, which llpc builds since they are supported
(doc/x86_isel.md, "Inline assembly"); the suite still carries the reduced IR
reproducer of the earlier failure. Results from these packages must remain
separate.

Every decode is compared byte for byte and output is deterministic sizes,
XXH64 hashes and status. There is no `bench.toml`; all workloads use timed
defaults. Regenerate references only with `nix develop -c scripts/regen-references`,
with clang/GCC agreement, independent hashes and system-xz stream checks.
For instruction counts without timing, use
`-c llpc -c llc -e '' --code-bytes --profile-summary`.

### lz4 and snappy on the shared compression corpora

`~/dev/compilerbench/dcperf/lz4_snappy` packages the two fast compressors of
DCPerf's FeedSim services and lzbench: nixpkgs' lz4 1.10.0 and snappy 1.2.2
sources, compiled directly into two programs, `lz4_bench` (C) and
`snappy_bench` (C++), over the corpus derivation of zstd and zlib, so the
ratios are comparable. Its README records the pins, licenses and workloads.

- **Workloads.** `lz4-test`, `lz4-train` and `lz4-ref` cover lz4's fast
  mode with acceleration, its default level and HC levels 9 and 12, as one
  block (`LZ4_decompress_safe`) and as the command line's frame, decoded
  whole and in 64 KiB pieces. `snappy-test`, `snappy-train` and
  `snappy-ref` cover snappy's levels 1 and 2, uncompressed flat and into
  64 KiB iovecs. `pgo-train-lz4` and `pgo-train-snappy` are the `--pgo`
  training workloads over a part of the corpus, skipped otherwise.
- **Target features.** snappy's `config.h` comes from the compiler's
  predefined macros instead of CMake probes, so `-march` decides as it does
  for every other unit: SSSE3 `pshufb`, SSE4.2 `crc32`, BMI2 `bzhi` and
  AVX `lddqu` where the target has them. With SSE4.2, snappy hashes with
  `crc32` and writes different bytes; the references are of that kind and
  hold for x86-64-v2 and newer targets, not for plain x86-64.
- **Inline assembly.** `snappy.cc` is compiled with
  `-U__GCC_ASM_FLAG_OUTPUTS__`, which turns its flag-output tag decoder
  (`=@ccz`) into snappy's plain C fallback for every configuration.
  Its `testl`/`cmovzq` and empty `asm` statements stay.
- **Independent checks.** The references are regenerated with
  `nix develop -c scripts/regen-references`: clang and GCC for x86-64-v2
  and clang for the host CPU must agree, every compressed result must
  decode with Python's lz4 and python-snappy (cramjam's Rust snappy), every
  lz4 frame must equal the lz4 command line's output, and every XXH64 that
  of `xxhsum`.

```sh
python scripts/bench.py --external-flake lz4_snappy=~/dev/compilerbench/dcperf/lz4_snappy \
  -c llpc -c llc -e '' --profile --profiler dynamorio
```

### jemalloc replaying allocation traces

`~/dev/compilerbench/jemalloc` compiles nixpkgs' jemalloc 5.3.1, all 67
units of the library, into two programs: `replay`, which replays allocation
traces, and `jemalloc_bench`, fixed-work kernels after jemalloc's own
`test/stress` patterns. jemalloc is configured once, in a derivation, with
the prefix `je_`, so it never becomes the process's malloc. Its README
records the pins, the traces' origins and licenses, and the workloads.

- **Traces.** Our recordings of CPython 3.13 (`PYTHONMALLOC=malloc`),
  sqlite3 and clang 21, made in the build sandbox with address
  randomization off, so that they repeat bit for bit, and published traces:
  Android bionic's SQLite benchmark trace and two of AOSP memory_replay's
  app traces. They are committed, compressed, so that the workloads stay
  the same when nixpkgs changes; the flake's `recordedTraces` and
  `publicTraces` make them again.
- **Checks.** Every allocation is tagged and checked at realloc and free;
  zeroing, alignment and usable sizes are checked, and jemalloc's per-thread
  byte counters must equal the drivers' sums. Decay is off
  (`je_malloc_conf`), as clock-driven purging would make the work vary.
- **Code shape.** Initial-exec TLS for jemalloc's thread state, C11 atomics
  (`lock`-prefixed instructions, `cmpxchg`, `xchg`, fences), `pause` as
  inline assembly, `ffs`, `clz` and `popcount` builtins, and a
  `allocsize` function attribute on the allocation entry points.
- **Outside the compared code.** compilerbench's `scripts/dso_share.py`
  finds the replays almost entirely in jemalloc and the replayer; the
  kernels spend a part in the glibc mutexes jemalloc locks its arenas with
  on uncached paths, and in the page faults of fresh large blocks. The
  drivers keep jemalloc's copies and zeroing small, and never copy or
  compare with a call of the C library themselves.

```sh
python scripts/bench.py --external-flake jemalloc=~/dev/compilerbench/jemalloc \
  -c llpc -c llc -c gcc -e '' --profile --profiler dynamorio
```

### libpng and libjpeg-turbo with setjmp error handling

`~/dev/compilerbench/imagecodecs` compiles libpng 1.6.58 with zlib 1.3.2
into `png_bench`, and libjpeg-turbo 3.1.4 with `WITH_SIMD=0` and the
arithmetic coder, all 101 units of its 8-, 12- and 16-bit build, into
`jpeg_bench`. Its README records the pins, licenses and workloads.

- **setjmp.** Both libraries leave errors by `longjmp`: libpng to the
  caller's `png_jmpbuf` or to `png_safe_execute` of its simplified API,
  libjpeg to an application's error manager. The drivers' decode and encode
  functions and libpng's `png_create_png_struct`, `png_safe_execute` and
  `png_free_jmpbuf` call `setjmp`; error paths read `volatile` locals the
  library calls updated. `png-errors` and `jpeg-errors` decode damaged
  copies of the corpus, so that most decodes end in a `longjmp`, some from
  inside the entropy decoders (`-x 1`, djpeg's `-strict`).
- **Corpus.** A committed 2.6 MB set of synthetic images, drawn by the
  suite's `scripts/gen-corpus.py`: PNG in every colour type, bit depths 1
  to 16, interlaced; JPEG baseline, progressive, arithmetic with restarts,
  grayscale, 12-bit and lossless 16-bit; libpng's PngSuite and test images
  come from its fetched source.
- **Checks.** Pixels and encoded streams are hashed per row with XXH64;
  every encode is decoded again, transcodes must keep the pixels. The
  references require clang, GCC and clang with `-ffp-contract=fast
  -march=native` to agree; decodes are compared with the pinned `djpeg` and
  with Pillow.
- **Outside the compared code.** zlib's inflate and deflate are part of
  every PNG workload. libpng's row copies go to the C library's `memmove`
  (1 to 8 %), and `png-suite` spends 16 % there and in libm's `pow` for the
  gamma tables of its tiny images; the JPEG workloads stay within 2 %.

```sh
python scripts/bench.py --external-flake imagecodecs=~/dev/compilerbench/imagecodecs \
  -c llpc -c llc -e '' --profiler dynamorio --code-bytes --profile-summary
```

### OpenSSL portable libcrypto on the shared corpora

`~/dev/compilerbench/openssl` is a separate split-flake suite with the same
restored, checksum-verified Silesia/Canterbury corpus derivation. Its README
records the current release tag, peeled Git commit, fetch hash, configuration
and licenses. The target builds libcrypto and the driver together with `no-asm`,
`no-threads` and `no-shared`; it excludes stock OpenSSL's assembly acceleration
and disables unneeded protocols and algorithms. Upstream still selects C
intrinsics such as its AVX2 base64 implementation; assembly-disabled does not
mean ISA-neutral. All selected units remain part of compiler coverage. The
README and generated unit manifest state the source count and the skipped
assembly files.

`--external-flake openssl=~/dev/compilerbench/openssl` covers AES CBC/CTR/GCM
with both key sizes, ChaCha20-Poly1305, SHA and BLAKE2 hashes/HMAC, fixed-key
RSA signing, RFC6979 ECDSA, X25519, ECDH and constant-time bignum
exponentiation. Cipher round trips compare every byte; authenticated modes
reject modified tags. Committed vectors and corpus outputs contain deterministic
checksums, digests, signatures and secrets. Fixed test keys/nonces and
fixed-seed TEST-RAND blinding avoid crypto OS entropy in measured paths; this is
a test configuration.

There is no `bench.toml`; workloads use substantial fixed repetition counts
and timed external defaults. References are regenerated deliberately with
`nix develop -c scripts/regen-references`, requiring clang/GCC agreement,
system OpenSSL checks and Python crypto/hash/integer oracles before publication.
OpenSSL's CLI lacks AEAD encryption support; Python cryptography supplies those
independent ciphertext/tag checks. For instruction counts without timing, use
`-c llpc -c llc -e '' --code-bytes --profile-summary`.

The complete portable target builds with llpc, including the unmeasured
AVX2 base64 unit. Compiler-coverage reproducers remain in the suite so later
changes can recheck those boundaries. Native/reference and instruction-count
results, their frozen compiler identities and measurement limits belong in
`doc/benchmark_log.md`.

Like the other external corpus suites, OpenSSL is **explicit opt-in only**;
it is outside default and full benchmark rounds and runs only on user request.

### CPython fixed-work pyperformance kernels

`~/dev/compilerbench/cpython` is a separate split-flake suite for the portable
CPython interpreter running curated stdlib-only pyperformance kernels. Its
README records the release/tag commits, licenses, selected C units, interpreter
configuration and fixed work. The measured executable is the interpreter built
from the common IR, including its static builtin modules; the harness does not
substitute a host Python or prebuilt libpython.

The GIL build uses computed gotos, with shared libraries, PGO, LTO, JIT and
the experimental tail-call interpreter disabled. The latter is opt-in and
requires a compatible `preserve_none` ABI; ordinary C-ABI tail calls do not
establish that support. Optional perf-trampoline assembly is outside this
portable non-JIT configuration. Other inline assembly and computed gotos
remain compiler coverage. The pinned same-version native Python generates
the frozen modules and interpreter tables at build time.

The independent corpus package contains the pinned stdlib, unchanged vendored
benchmark scripts, fixed inputs and an adapter that exposes semantic results
instead of elapsed times. There are no pyperf workers, virtualenvs, pip,
network access, calibration or clock-based stopping conditions. Explicit
`BENCH: environment` settings fix `PYTHONHASHSEED` before startup and bind
`PYTHONHOME` to the private runtime. Workloads print stable semantic checksums;
they have no `bench.toml` and retain timed defaults. Reference regeneration is
deliberate, through `nix develop -c scripts/regen-references`, requiring native
clang/GCC agreement, repeat output and independent mathematical checks.

```sh
python scripts/bench.py --external-flake cpython=~/dev/compilerbench/cpython \
  -c llpc -c llc -e '' --code-bytes --profile-summary
```

This suite is **explicit opt-in only**, outside default and full rounds.
Compiler-coverage failures, reduced LLVM inputs and unavailable comparisons
are reported explicitly; failed units must not be replaced to obtain counts.
Frozen compiler identities and results belong in `doc/benchmark_log.md`.

### folly's datacenter-tax kernels (C++)

`~/dev/compilerbench/dcperf/folly` takes the library kernels DCPerf's
WDLBench measures, as six fixed-work drivers: F14 hash tables, byte and
integer hashes, CRC-32C/CRC-32, varints and GroupVarint, `folly::to<>`
conversions with their exceptions, and IOBuf chains, cursors and queues.
It is the first C++ external suite. Its README has the pins, the units each
program compiles and the reference regeneration.

- **What is compared.** Each program compiles its driver and every folly
  unit it runs, and `conv` also double-conversion's; no program links
  `libfolly.so`. nixpkgs' folly gives only the headers (CMake's
  `$<COMPILE_ONLY:Folly::folly_deps>`). What stays prebuilt is the C and
  C++ runtime (glibc 2.42, GCC 15.3's libstdc++ and libgcc_s) and, for
  `iobuf`, glog's CHECK failure path. Instruction counts include the shared
  runtime code unchanged on both sides, and in `conv`, `f14` and `iobuf`
  that is a fair share: glibc's `memcpy`, `memcmp`, `strncmp` and `malloc`
  under `std::string`, F14's node and string tables and IOBuf's copies, and
  the unwinder under `to<>`'s exceptions. compilerbench's
  `scripts/dso_share.py` measures the share per workload and configuration.
- **Linking.** The sources package keeps the link stanzas of CMake's
  `build.ninja`. Their `LINK_LIBRARIES` name the shared libraries by absolute
  store path with an `-Wl,-rpath`, which the harness passes through
  unchanged; no harness change was needed for C++.
- **Recording include directories.** Nix's compiler wrapper adds the include
  directories of a derivation's `buildInputs` itself, and CMake then omits
  them from `compile_commands.json` as implicit. The sources derivation
  clears `NIX_CFLAGS_COMPILE` before configuring, so that the recorded
  commands name every directory bench.py's own clang needs. A new suite with
  `buildInputs` needs the same.
- **Native reference builds.** The wrapper also drops `-march=native` unless
  `NIX_ENFORCE_NO_NATIVE=0`; the suite's regeneration sets it, so that its
  host-CPU cross-check compiles the SSE4.2 paths that bench.py's `--march
  native` builds.
- **Target intrinsics.** The checksum program needs `llvm.x86.pclmulqdq`
  besides the SSE4.2 `crc32` intrinsics. Its CRC units carry `-mpclmul` in
  their compile commands, as folly's own build gives them: folly picks the
  hardware path at run time by SSE4.2 alone, and `--march x86-64-v3` does
  not imply pclmul, so clang would reject the intrinsics. The hash
  program compiles FarmHash's `farmhash.cpp`, whose variant for AES-NI
  targets uses `aesimc`. No kernel runs that variant: the kernels call the
  portable `Fingerprint64`, and FarmHash's `Hash32` prefers its SSE4.1
  variant. folly's `farmhash_test.cpp` checks it against known answers.

```sh
python scripts/bench.py --external-flake folly=~/dev/compilerbench/dcperf/folly \
  -c llpc -c llc -c gcc --march native -e '' --profile --profiler dynamorio
```

This suite is **explicit opt-in only**, outside default and full rounds.
Results and the compiler identities they measure belong in
`doc/benchmark_log.md`.

### Doom playing the shareware demos

`~/dev/compilerbench/noncommercial/doom` is a separate split-flake suite for
Headless Doom, id Software's linuxdoom with its undefined behavior and
non-determinism fixed, playing the three demos of the shareware `doom1.wad`
1.9. **It may only be used non-commercially**, as everything below
`noncommercial/`: the shareware data carries no license text, and the
engine's files carry the DOOM Source Code License. Its README records the
source commit, the idgames download of the shareware release and its hash,
and the licenses. The engine sources are unmodified; the suite's
driver replaces only upstream's platform layer, clock and frame CRC. The code
is C throughout, with no assembly; the renderer's column and span loops take
about half of the instructions.

`--external-flake doom=~/dev/compilerbench/noncommercial/doom` exposes
`demos` (upstream's view above the status bar) and `fullscreen` (the full
320x200 view). Both
hash every frame's screen and palette and record each demo's final player
state, so a wrong picture or a game out of sync fails. There is no
`bench.toml`; both workloads use timed defaults. References are regenerated
only by `nix develop -c scripts/regen-references`, with clang/GCC agreement
and checks against the demo lumps, other view sizes and replays. For
instruction counts without timing, use
`-c llpc -c llc -e '' --code-bytes --profile-summary`.

### Quake 2 playing the demo's attract demo

`~/dev/compilerbench/noncommercial/quake2` is a separate split-flake suite for
Headless Quake 2, id Software's Quake 2 3.19 with its game, software renderer
and openlibm statically linked, playing the attract demo of the Quake 2 demo
release. **It may only be used non-commercially**: the demo's data is under
id's Limited Use Software Demo License. Its README records the source commit,
the idgames download and its hash, and the licenses. The engine sources are
unmodified; the suite's driver replaces only upstream's headless video layer.
The code is C without assembly, mostly floating point in the renderer, and
compiles with `-ffp-contract=off`: with FMA under `-march=native`, contracted
multiply-adds would change the pictures.

`--external-flake quake2=~/dev/compilerbench/noncommercial/quake2` exposes
`demo` (the demo twice at 400x300) and `demo-640` (once at 640x480). Both hash
every frame's screen and palette. There is no `bench.toml`; both workloads use
timed defaults. References are regenerated only by
`nix develop -c scripts/regen-references`, with clang/GCC agreement and
checks of repeated runs and other resolutions. For instruction counts without
timing, use `-c llpc -c llc -e '' --code-bytes --profile-summary`.

### SPEC CPU2006 (redistributable sources)

`~/dev/compilerbench/spec2006-redist` is such a suite: 403.gcc, 445.gobmk,
456.hmmer and 462.libquantum from the SPEC-modified sources of
[spec-cpu2006-redist](https://github.com/miyuki/spec-cpu2006-redist), which
its flake fetches at a pinned revision, 37 workloads over the test, train
and ref inputs. None of SPEC's sources are in either repository.
`test/unit/test_spec2006redist.py` checks the tests it writes, from that
directory or the one `$SPEC2006_REDIST_SUITE` names, and skips without it.

```sh
python scripts/bench.py --external-flake spec=~/dev/compilerbench/spec2006-redist
python scripts/bench.py --external-flake spec=~/dev/compilerbench/spec2006-redist \
  -c llpc -c llc 445.gobmk/train ref.166
```

Without names the train inputs run, timed, and the test inputs, untimed;
the ref inputs run when named. CMake writes this policy into each `.test`
with BENCH metadata; the suite needs no `bench.toml`. The redistributable
sources include no outputs, so the references are committed in the suite,
made with the pinned clang and checked against gcc; every check is an exact
`diff`. Its README lists what is left out and why (perlbench has no SPEC
sources there, hmmer's swiss41 database is missing, the rest is Fortran or
unmodified upstream code), how to regenerate the references, and how to
configure a build directory by hand.

## Callgrind processes and threads

Select `--profiler callgrind` to use this protocol. DynamoRIO is the default;
its process policy is described under "DynamoRIO profiling" below.

`Ir` is the sum of Callgrind's recorded instruction summaries, including
shared libraries, across every process/image and disjoint dump segment.
`--trace-children=yes` follows exec; `--separate-threads=no` combines all
threads of a process, so thread work is counted once without extra dumps.
The executable's annotated assembly and instruction database count only its
own instructions, summed across processes; an exec helper's addresses cannot
alias the benchmark's addresses in either consumer.

A single-process run keeps the original raw `PROGRAM.callgrind` format and
instruction count. Per-process filenames use `%p`. If several profiles or
exec startup messages are detected, that probe is discarded and the run is
repeated with the small LLVM IR preload in `scripts/bench_callgrind.ll`:

- A `pthread_atfork` child handler dumps inherited counters as a named prefix
  snapshot and zeroes them. The snapshot is retained for inspection but
  contributes zero to the reported total: parent work is counted once.
- Dumps before libc exec entry points preserve work before an image is
  replaced. An environment image counter distinguishes successive images
  of the same PID, including their numbered dump parts.
- The helper is built by clang only for process profiles. Perf and ordinary
  executions never receive its preload environment. Unmarked single-process
  profiles never load it either. Process-mode global Ir includes its small
  loader/helper cost; executable-only annotations exclude that cost.

`profile_processes = true` in a benchmark entry skips the probe. PAQ8p uses
this setting because it compresses in a child and decodes in the parent.
Other callers are detected automatically. A source scan of the listed
programs also found potential fork/exec/popen paths in lemon, siod,
unix-smail, ClamAV, kimwitu++, lua and office-ispell; pthread users include
SQLite, ClamAV and SMG2000. Some paths depend on build options or inputs;
a source match does not mean the benchmark executes them. Espresso and
TimberWolfMC only declare popen in their portability headers.

Process mode supports dynamically linked Linux/x86-64 programs using normal
libc fork/exec entry points. Exec must preserve the profiling environment.
Unsupported child instructions and Valgrind option failures reject the run,
not cache a partial total. Forks bypassing the registered handler are rejected
where detected, including children that later exec. Direct fork/exec
syscalls, vfork/posix_spawn, custom exec environments and background children that outlive the benchmark are outside this protocol;
benchmarks must wait for their children and join their worker threads.

For process runs `PROGRAM.callgrind` is a JSON manifest, not a raw profile.
Its `profiles` list holds file, PID, image, command and contributing `Ir`;
an inherited snapshot has `Ir: 0` and its raw count in `inherited_Ir`.
Paths are relative to the resolved manifest (follow its cache symlink).
Pass an individual listed file to `callgrind_annotate`. The benchmark JSON
also includes the per-profile list. `PROGRAM.callgrind.asm` and
`--instruction-db` combine all contributing profiles of the benchmark image.

One deterministic cache key covers the entire run: executable/input
contents, tool versions, profiling options, process hint and helper source
hash. PIDs and temporary output paths are not key material. All raw segments
and the combined result are published in that same entry. Derived assembly
and instruction rows hash the manifest and its raw files. Old entries with
potentially overwritten child data are not reused under the new format.

The known-work LLVM IR fixture calls a four-instruction function in the
parent, its thread, the child before exec and two successive exec images:
the total must be exactly twenty. It also checks a non-forking run, cache reuse
and image address separation without requiring a benchmark suite or quiet hardware.

## CPU selection and interference

Perf defaults to P-cores (`--core p`). After compilation the harness samples
CPU activity for 200 ms, considering each candidate's SMT sibling as well as
the candidate itself, and chooses the least busy physical core inside its
launch affinity. A machine without hybrid PMUs uses its ordinary cores;
`--core e` requires an E-core PMU. `--cpu N` explicitly overrides selection;
`--core any` leaves execution unpinned and can mix core types.

Keep the launch affinity broad enough for a measurement core and a separate
controller core. During perf the harness moves itself and its child perf
controller away from both logical threads of the selected physical core;
only the measured program is pinned there. If the launch affinity contains
only that core, a warning explains that isolation is unavailable. The selected
CPU, P/E type, SMT siblings and controller affinity appear in startup output
and JSON. Compilation, checks and profiling retain the launch affinity and
do not sample activity or select a perf CPU.

A short snapshot cannot guarantee later quiet. The existing `disturbed` note
still marks samples with more than 5% sibling activity, measured in 10 ms
kernel ticks; very short runs cannot establish that they were undisturbed.
Prefer a quiet window even on E-cores, which avoid SMT contention but still
share caches, memory bandwidth and power budgets. `perf.lock` serializes
fresh measurements within one state directory, not across different states.
Previously cached perf samples are not reused with the controller-isolation
protocol. No topology selection or affinity change makes busy-machine timings
reliable.

### Code or placement

A change that moves code can gain or lose about 1.5% of cycles in a
workload through placement alone: the offsets inside a function and its
distance to other hot functions change. `--offsets` does not separate that
from the code. Its padding moves every function by the same amount, and
hot functions, aligned to 64 bytes, keep their distance to each other, so
an effect of that distance shows at every offset. Links that put every
function with unchanged text at the same address in both builds, and the
executed changed ones at equal starts, do separate them: what stays is
code. The hook that makes such links from `--no-run` builds, with the
bench.py patch it needs, is kept outside the repository
(`bench_reports_keep/equal_address/`, with a README); doc/benchmark_log.md
has the case that showed the difference.

## BOLT instrumentation

`--profiler bolt` takes the instruction profile of `--profile`
(`--callgrind`), `-e ''`, `--profile-summary` and `--instruction-db` from
BOLT's binary instrumentation instead of DynamoRIO (see "DynamoRIO
profiling" below). llvm-bolt comes from `LLVM_BOLT`, or
from PATH; the flake pins one with the nixpkgs revision of the tables:

```sh
export LLVM_BOLT=$(nix build .#bolt --print-out-paths)/bin/llvm-bolt
.venv/bin/python scripts/bench.py -e '' --profiler bolt --profile-summary \
  -c llpc -c llc PROGRAM...
```

The program is linked a second time with `--emit-relocs`, as
`PROGRAM.relocs`, which BOLT needs to move code; the run refuses it unless
its mapped sections equal those of `PROGRAM`, so the counts belong to the
measured executable. That link keeps sections the plain one drops because
they are empty: each object's `.note.GNU-stack`, `.tm_clone_table`. They
change no address, but they renumber the sections after them, and a
symbol the executable exports, such as a program's own `getopt_long_only`
that libc also defines (403.gcc, 445.gobmk), names its section by number in
`.dynsym`, which the loader maps. The comparison
(`loaded_identity()`) therefore leaves out empty sections and hashes the
name of a dynamic symbol's section in place of its number.
`llvm-bolt -instrument` rewrites it to count the edges of
each function's spanning tree, the instrumented program runs once like
callgrind's (same directory, input and exit status check), and at exit its
runtime completes the edge counts and writes an fdata profile.
`scripts/bolt_profile.py` turns the profile into callgrind's row shape: a
count per instruction of `PROGRAM`, taken and fallthrough per conditional
branch. BOLT's printed control-flow graphs cannot be used for that: their
instruction offsets add up re-encoded sizes and drift from the input after a
relaxed jump. The module reads only the function list from them (names,
addresses, sizes, whether BOLT could follow the control flow) and rebuilds
the counts from the fdata edges, which carry input offsets, and objdump's
instructions; its docstring has the rules. Within a block every instruction
gets the block's count by construction, except a jump that ends a block
after a conditional branch, which gets the branch's fallthrough.

Its `Ir`, labelled `bolt` in reports and the DuckDB `profiler` column, counts
only the instructions of the executable's own functions. Unlike callgrind's
and DynamoRIO's it excludes the loader, shared libraries (libc's `memcpy`,
`printf`) and PLT stubs, which BOLT does not instrument. The rows otherwise
agree with callgrind's instruction for instruction, with these known
differences:

- BOLT leaves alone functions whose control flow it cannot follow,
  "non-simple" ones: mostly an indirect jump whose jump table it does not
  recognize, because the table's address was computed in another block,
  spilled or hoisted out of a loop, or an indirect tail call it rejects.
  Their instructions count zero. Which functions these are depends on the
  compiler, so a comparison can miss different work in each configuration:
  bench.py prints the functions it did not count that the program entered,
  with their entry counts, and the JSON lists them under `profiles`. crt's
  `register_tm_clones` and `deregister_tm_clones` are always among them;
  the console leaves those two out.
- After a call that does not return, such as `_start`'s call of
  `__libc_start_main`, the next instruction counts as executed once per call.

BOLT rewrites any code its disassembler knows, including AVX-512 and GFNI,
which valgrind cannot decode; the instrumented program still needs a CPU that
runs them. Threads share the counters, which BOLT increments atomically.
Fork and exec are not supported: a forked child writes the counts its parent
had at the fork once more, and an exec loses those of the replaced image, so
a run that leaves more or fewer than one profile fails as BOLT. The cache key
is callgrind's runtime key with the llvm-bolt binary and version, BOLT's
options, the linker and the CPU (programs may choose code by CPU features);
the instrumented program itself is never cached, since the path of its
profile is part of it. `PROGRAM.bolt.fdata` and `PROGRAM.instructions.csv`
link to the cached profile and rows, which `bench_diff.py dynamic` reads too.

## Instruction-only runs and named variants

`-e ''` disables perf and implies `--profile`, so it reports `Ir` rather
than only static counts. `--no-run` suppresses both measurements while
retaining build/output checks. An explicit `--profile` profiles every
successfully checked input, including `untimed` entries; that
setting only suppresses perf. Console, HTML and JSON retain those Ir counts.

A source path selects all configured variants of that source. To select only
the larger timed variant, use its displayed argument name, for example
`bigfib@th_75000`; the `@` suffix joins arguments with underscores. Exact full
names and final path components take precedence over substring matches.

## What runs side by side

Each resource has a limit of its own; there is no `-j`. `--build-jobs`
bounds the work done here: clang's IR, the assembly entries the run needs
and the cache lacks, each once and the largest units first
(`distinct_assembly()`: the workloads of a program share its units, and
since the store takes no locks, programs built side by side would otherwise
each compile what the others are compiling), linking and the output checks.
`--remote-jobs` bounds the llpc compile requests in flight to
`LLPC_SERVER`, beside those; the server limits its own compilations.
`--profile-jobs` bounds the profiler runs. A PGO training builds and runs
its program in one step and takes the smaller of `--build-jobs` and
`--profile-jobs`. Linking and the output check run one program at a time
when anything is timed, so that nothing else runs beside a perf
measurement. The configurations of one program always follow each other:
they share its run directory, and the first output is the reference of the
others where the suite supplies none.

Their timing runs after all of them are linked and checked, interleaved
run by run: with two configurations and two code offsets each, one round
runs a0, a1, b0, b1, and `--repeat` rounds follow (`perf_stat()`). The
machine has slow phases of seconds, in which a program runs a few percent
slower whatever its code (doc/benchmark_log.md has a case). Timed as one block per
configuration, all runs of main and then all of the experiment, such a
phase fell on one side and showed a difference the code does not make;
taking turns spreads it over all of them. The median of the repetitions
per offset and the mean over offsets are as before. Samples are reused
only for all of a program's executables at once, when they were taken in
one such session (below); otherwise all of them run again in turn.

The defaults suit every run: parallel profiler runs count the same
instructions as serial ones, and timing has no limit to set, since the
timed programs run one at a time and each fresh measurement takes
`perf.lock`. `perf.lock` does not keep other processes quiet, so timing
keeps its quiet windows (see "CPU selection and interference"). `--help`
has the details.

A comparison of an experiment with its base costs least when:

- the base is a checkout that stays as it is (`-c base=llpc:PATH`, a
  frozen worktree of main) rather than the snapshot the experiment was
  committed to. Assembly keys hash the compiler's code, so every commit
  that touches the compiler recompiles its base, while the frozen one
  comes from the cache from its second run on;
- one variant is measured at a time, chosen on small inputs first; each
  configuration compiles every unit;
- timing is left out (`-e ''`) until the counts name the programs worth
  timing.

## Progress

stdout holds only the result tables; progress goes to stderr, and as JSON
lines to `status.jsonl` in the run's work directory, whose path the run
prints first (`scripts/bench_status.py`). Every job is one entry of its
phase: a PGO training, a program's IR, an assembly unit (local or a request
to `LLPC_SERVER`), a program's build, its link and check or its timing, and
its profile. A status block every `--status-interval` (default five
minutes) counts each phase's jobs, the jobs left by kind, the failures, and
lists the jobs over two minutes, telling a request that waits for a busy
server from a running compile. A line follows when a suite's workloads are
done, and the final block ends with the five slowest compile actions, fresh
timings and fresh profiles. Every line starts with its kind (`status`,
`suite`, `slowest`), its fields in a fixed order, for grep; programs read
the event file. `-q` leaves out progress and informational lines; results,
warnings, failures and errors remain, and the event file is still written.

## Code size

`--code-bytes` measures how large the code is and how large the code that
runs is, side by side for every configuration with the ratio to the first:

```sh
.venv/bin/python scripts/bench.py -e '' --code-bytes \
  --summary-top 10 -c llpc -c llc --html sizes.html PROGRAM...
```

Four numbers per program, each without alignment padding:

- static instructions and static bytes: the instructions of the objects
  `link()` assembles from the configuration's assembly, the program's own
  code, and the sum of their encoded lengths. crt, PLT stubs and libraries
  are not part of it; neither are data in other sections, such as jump
  tables and constant pools.
- executed instructions and executed bytes: from the selected profiler's
  counts of the executable's instructions (DynamoRIO by default), each
  instruction of those functions as often as it ran, and its length as
  often. Executed bytes are a measure of the instruction stream the front
  end decodes, not of cycles or of the cache footprint, which the static
  bytes of the hot functions describe better.

Padding is what assemblers and linkers fill alignment gaps with: `nop` of
any length and `66 90`, which objdump prints as `xchg %ax,%ax`
(`asm_summary.is_padding()`). Executed padding is the nops that run into an
aligned loop header. It changes with every shift of the code in front of
it, so a change that only shortens or lengthens instructions moves executed
instruction counts that include it; the Ir counter and `--profile-summary`
include it, `--code-bytes` does not. A `nop` the program asks for counts as
padding too. `--include-padding` counts it in all four numbers, for the
code's full extent in memory and the full stream the front end decodes;
the headings then say "with alignment padding", and JSON has
`code_padding: true` per result.

The lengths come from objdump with `--insn-width=15`, which keeps every
encoding, x86's longest included, on its instruction's line. The cached
instruction rows (`PROGRAM.instructions.csv`) have them in a tenth column,
and the DuckDB `instructions` table in `size`, so the executed bytes of a
selection are `sum(count * size)`.

The console prints a table per number, programs by configuration with
totals, and then for each program the `--summary-top` functions with the
most executed bytes in the first configuration (static bytes when it ran
without a profile), executed and static bytes side by side. HTML has the
totals as columns of its workload table, per configuration, and no table of
functions. JSON has
`code_size` per result: each function's `insts`, `bytes`, `executed` and
`executed_bytes`. With `--no-run`, only the static numbers. Workloads of
one program, such as zstd's, each repeat its static numbers, and the totals
add them up once per workload. Functions match by symbol name, as in
`bench_diff.py`; static functions of the same name in different units add
up. With `--profiler bolt`, the functions BOLT leaves uncounted (see "BOLT
instrumentation") show no executed bytes.

`bench_diff.py dynamic` reads the same rows and adds executed bytes and
executed padding to its totals; the B - A percentage of bytes is of A's
bytes. With `--include-padding`, its bytes include the padding's bytes.

## Cache keys

Measurements are keyed by what decides them, so that checkouts, runs and
shells share them where nothing that runs differs, and never where
something does.

### Entries

Every cache entry is one file, `data/<hash>.<kind>`, its name the SHA-256
of a description of everything that decides its content (`digest()`). It
is written under a temporary name, `.tmp-<pid>-<random>.<hash>.<kind>` in
the same directory, and moved into place by `os.replace()` once complete
(`ArtifactStore.file()`). A reader therefore finds a whole entry or none;
a run killed while making one leaves only its temporary, which no reader
takes for an entry and eviction removes once it is a day old. No lock
guards an entry: two processes that make the same one at once make the
same content (perf samples differ, but either is a valid measurement), and
the last rename wins. A missing file is a miss, and the reader makes the
entry.

A run reads the entries it uses through hard links in its private
`work/run-*` directory (`bench_cache.pin()`): the IR under `ir/`, the
assembly next to the executables, the instruction rows and the perf
results next to their executable. Eviction can take an entry's name away,
but not what a run has linked. A kind whose artifact is several files, the
compiler snapshot and the profiles with their segments, is one tar file,
unpacked into the run that uses it (`ArtifactStore.archive()`;
`PROGRAM.dynamorio.d`, `PROGRAM.callgrind.d`, `PROGRAM.bolt.d`).

The compiler snapshot, which every run of an llpc configuration needs
whole, is unpacked once instead: its first use unpacks the archive into a
directory entry, `data/<hash>.llpc_source.tree`, under a temporary name,
writes the bytecode of its modules for the checkout's interpreter there
(`compileall`, with timestamp validation, which the links share with
their sources), and renames it into place; a process that loses the race
discards its own. Each run then hard-links the tree's files into its
`compilers/LABEL` (`ArtifactStore.link_tree()`), so runs share its files,
bytecode included, and eviction cannot take a run's links away. Python
writes bytecode it finds stale, for another interpreter for instance, by
rename, which replaces the run's link and leaves the shared file alone. A
tree that goes while a run links it makes that run unpack the archive as
before.

Two things in the state are directories, as exceptions:

- **The CMake build of the test suite** (`data/<hash>.suite_build`, with its
  benchmarking-only sibling `.suite_build.benchmarking`). CMake records the
  build's own path in it, so it cannot be configured elsewhere and renamed
  into place. It is configured in place under `<hash>.suite_build.lock`, a
  kernel-released flock that leaves nothing stale, and is complete once
  `.configured` exists, made last; a build without it is configured again.
  The benchmarks' shared inputs that their setup generates in it are made
  under the build's `.bench.lock`. Configuring takes seconds, so each run
  could configure its own; but its path would then be in the units' flags (`-I<build>/include`) and so in every IR key,
  which would have to normalize it, and the generated inputs would be made
  again by every run. The lock is the smaller exception.
- **Toolchain links** (`toolchains/<package>-<hash>`), Nix out-links that
  are garbage collector roots for their store paths; Nix replaces them
  atomically. A use touches the link, not the store path.

`dynamorio/` is no cache entry: `drrun` registers each process it runs
there (`DYNAMORIO_CONFIGDIR`) and removes the file again; garbage
collection leaves it alone.

Apart from these, the only lock is `perf.lock`, which serializes fresh
timing (see "CPU selection and interference").

### What each key covers

| Artifact | Entry | Key |
|---|---|---|
| Suite IR | `<h>.ll`, one per translation unit | suite path and commit (clean checkout), clang or clang++ (resolved path, version), the suite's flags, `-march` and, for `native`, the CPU identity, the Nix wrapper variables and PATH, the unit's source path and flags, the harness code |
| LTO IR (`--lto`) | `<h>.ll`, one per module the LTO run makes | the suite IR's fields for every unit of the program (an external program's build and the contents of every unit's source and headers instead), the mode, `llvm-lto2` (path, version) and its options, the symbols kept visible, the module's index, harness (doc/bench_lto.md) |
| Training profile (`--pgo train`) | `<h>.profdata`, one per program and training input | the suite IR's fields, the instrumentation flags, the compilers, every unit's source and flags, the libraries, the training input (kind, arguments, stdin, runtime directory name and file contents, environment; paths into a private runtime copy named by its origin, as in the runtime key), `setarch -R`, `llvm-profdata`, harness (doc/bench_pgo.md) |
| Profile-guided IR (`--pgo`) | `<h>.ll`, one per unit or LTO module | the plain or LTO IR key's fields, the profile's SHA-256 and the profile-use flags (doc/bench_pgo.md) |
| External IR | `<h>.ll`, one per unit | the build directory, the contents of the source and of every header clang reads (`clang -M`), compiler, flags, `-march`, CPU for `native`, environment, harness |
| llpc snapshot | `<h>.llpc_source.tar` | the hashes of the compiler's files (see below) |
| llpc assembly | `<h>.s` | compiler file hash, interpreter (binary hash, installation, version), IR contents, cg_test.py options, `PYTHON*` variables, harness |
| llc assembly | `<h>.s` | llc's resolved path and version, `-O3 -relocation-model=pic`, IR contents, `LLVM_*` variables, harness |
| gcc assembly | `<h>.s` | bench-gcc's store path and version, its whole command, the contents of the source and its headers, CPU for `native`, environment, harness |
| Assembled unit | `<h>.object`, JSON naming an object by SHA-256; the bytes are `<h>.o`, keyed by that hash | one unit’s assembly contents, assembler identity and environment, assembly command flags without paths, harness |
| Linked image | `<h>.link`, JSON naming the image by SHA-256; the image is `<h>.exe`, keyed by that hash | the contents of every unit's assembly in order, the assembler (clang's resolved path and version, or bench-gcc's store path and version for gcc's output) and its environment, the linking driver (clang or clang++) and its environment, the link command without paths (libraries, `-lm`, `--emit-relocs`), the contents of every library given as a file, harness (see "Linked images") |
| Static code sizes (`--code-bytes`) | `<h>.code_sizes` | the objects' fields of the linked image's key, objdump, `--include-padding`, harness |
| Perf samples | `<h>.perf`, JSON of every measurement | runtime key (below), perf's path and version, the CPU number, CPU identity (vendor, family, model, stepping, microcode, flags), host, kernel, frequency governor and energy preference, turbo, SMT, address-space randomization, events, PMU, repetitions, run order (`interleaved`; samples timed in blocks match no key of this version), harness |
| DynamoRIO profile | `<h>.dynamorio.tar` | expected exit, runtime key, DynamoRIO's store path, version, client hash, options and format, CPU identity, kernel, harness |
| Callgrind profile | `<h>.callgrind.tar` | expected exit, runtime key, Valgrind, options, the helper's source and compiler, process hint, CPU identity, kernel, harness |
| BOLT profile | `<h>.bolt.tar` | expected exit, runtime key, llvm-bolt, options, linker, CPU identity, kernel, harness |
| Annotated disassembly | `<h>.asm` | the profile's contents, executable identity, objdump, harness |
| Instruction rows | `<h>.csv` | the profile's contents, executable identity, objdump, harness |
| Suite build | `<h>.suite_build/` | suite path and commit, clang, clang++, tclsh, the configured subdirectories |
| Toolchain | `toolchains/<package>-<h>` | the package and the contents of `flake.nix`, `flake.lock` and, for DynamoRIO, `tools/dynamorio` |

The runtime key of a measurement is the executable's identity, its
arguments, stdin, the name of its runtime directory and the contents of
its files, and the environment it runs in. An external program runs in a
private copy of its runtime directory, below the run's randomly named
directory, and paths into that copy in its arguments and environment are
keyed as the paths of the directory copied (`runtime_origin`), so that
the key is the same in every run; a training profile's key names its
training runs the same way. Measurements are keyed by what the
executable is, not by how it was made (see "Linked images" for how it is
made once). `--code-bytes` takes the static sizes from a `code_sizes`
entry and the executed ones from the instruction rows: an identical
executable takes both from the cache.

- **The harness.** A key includes `code_identity()` of the bench.py code
  that makes the artifact: the source of that function, of the functions,
  classes and constants of bench.py it refers to, transitively, and the
  whole file of any other module of `scripts/` it reaches (asm_summary,
  dynamorio, bolt_profile). Changing how an artifact is made or read
  misses its old entries, without a format number to remember to raise;
  an edit elsewhere in bench.py keeps them. Names are followed in the
  globals of the code using them, attribute names included, which errs
  towards hashing more.
- **The llpc compiler.** llpc assembly is keyed by the content of the
  compiler, not by a commit (`compiler_files()`): the tracked files of its
  packages and `cg_test.py`, without docs, READMEs or test trees, the
  generated tables of `x86/gen` (ignored by git, but what the code reads),
  and the interpreter. A commit that changes docs, tests or scripts alone,
  or the same code in another checkout, reuses the assembly; regenerated
  tables do not. At the start of a run each llpc configuration's compiler
  is stored under that hash (`snapshot_compiler()`) and unpacked into the
  run, which compiles from there, so editing the checkout while a run goes
  on reaches none of its builds. `test_compiler_manifest_covers_local_imports`
  checks that the files cover what a compilation imports.
- **Uncommitted changes.** A checkout with staged, modified or untracked
  files is refused, as the cache would otherwise mix code no commit names,
  unless `--allow-dirty` asks for it: then the snapshot holds the changes,
  untracked compiler files included, and keys the cache like any other;
  the instruction database records the compiler as the commit plus
  `+dirty:` and the start of the snapshot's hash. The llvm-test-suite
  checkout still has to be clean.
- **Executables.** A Nix shell's stdenv setup puts `-rpath $out/lib` in front
  of `NIX_LDFLAGS`, where `out` is `outputs/out` below the checkout the shell
  was opened in. The directory does not exist, so no library comes from it,
  but it names that checkout in every executable's RUNPATH, which is part
  of the loaded `.dynstr`, whose length can move what follows it: the same
  assembly linked from two checkouts gave two executables, and their
  measurements were not shared. `without_self_rpath()` drops that one flag
  from the environment the
  compilers run in; the store directories that choose glibc and the GCC
  runtime stay, and so do any flags a configuration adds.
- **Executable identity.** Perf, instruction profilers, their annotations and the
  instruction database key the executable by `executable_identity()`: its
  entry point, every section the loader maps (code, data, `.interp`,
  `.dynamic` with NEEDED and RUNPATH) with its address, and the symbol
  table and its names, from which callgrind and objdump name functions. The
  file layout, `.comment`, debug sections and a build-id note are not part
  of it. An llc and an llpc build whose code and symbols are the same share
  measurements; any difference in what runs, an address included, does not.
  A file that is not an ELF executable hashes whole.
- **Environment.** A compiler's key hashes the variables it reads: clang's
  the Nix wrapper's (`NIX_*`) and PATH, llpc's the interpreter settings
  (`PYTHON*`), llc's LLVM's own (`LLVM_*`). llc is named by its resolved
  path and llpc runs no other program, so PATH, which differs between
  shells running the same compilers, is not in theirs. The rest of a
  shell's environment differs between sessions: the per-shell temporary
  directory, terminal and agent identifiers, the checkout as `PWD` and
  `out`. Benchmarks run in an environment built from scratch
  (`BENCHMARK_ENV`), as lit runs the suite's tests, and their keys hash
  it: a program's run, where its stack starts included, depends on its
  environment's size. `PATH` is bench-path's, which has the tools in
  front of the program (`prlimit`, `taskset`), or with `--host-path` the
  shell's ("PATH");
  `HOME` is `/dev/null`, so that no program reads the user's files
  (sqlite3's `~/.sqliterc`), and `TZ` is UTC on every machine. A workload
  that needs another value sets it in its `environment` table; none does.
  As under lit, no locale variable passes, so the programs run in the C
  locale. A shell's locale may be missing from the glibc the programs
  link, Nix's on another distribution, where consumer-typeset's
  `setlocale()` fails and it stops. DynamoRIO registers each process in
  a configuration directory under `$HOME`; `drrun` gets
  `DYNAMORIO_CONFIGDIR`, `STATE/dynamorio`, which is the same path for
  every configuration.
- **Runtime directory.** A program runs in a copy of its directory under the
  state, named as the original; the key names the directory and hashes its
  files, not where the original or the state is, nor the executable and
  the `PROGRAM.*` files bench.py leaves next to it.
- **Profiles and the kernel.** Instruction counts include the code of the
  vDSO, which is the kernel's, so profile keys name the kernel release.

### Linked images

`link()` makes the executable of a configuration's assembly: it assembles
each missing unit into `PROGRAM.objects/unit-N.o`, reuses cached objects
for the others, and links them. The image
depends on nothing else, not on the workload, its directory or the names
of the files, so all workloads of a program are the same image, and so is
each perf offset of them: every openssl workload links the same 699
units per configuration. The cache therefore keeps it.

- **Two entries.** A `link` entry, keyed by what decides the image (the
  table above), holds the image's SHA-256; the image is the `exe` entry of
  that hash. A hit hard-links the image to the run's `PROGRAM`, like any
  pin, and hashes it: an image that does not match is linked again and
  replaced. Two configurations whose assembly makes the same image, such
  as llc and an llpc that change nothing, share its entry.
- **Once per image.** The workloads of a program run side by side, and
  the store takes no locks, so each would link the image while the others
  are linking it. After the builds and before the workloads, the run
  therefore links each distinct image the cache does not have once
  (`distinct_links()`, as `distinct_assembly()` does for the units),
  different images side by side, and with `--code-bytes` makes their
  code sizes from the objects; the workloads then find both.
- **Names are no input.** Neither clang nor GNU as records the name of the
  file it assembles unless the assembly does with `.file`, which is then
  its content, and the linker records no object or output path, as the
  objects' fixed names keep clang's temporary names out. The run's paths
  of the assembly are not in the key; their contents in order are.
  `--offsets` pads the first unit's `.text`, or its `.text.hot.` if any
  unit has one, as the linker puts that in front of `.text` (`padded()`).
  That is other content and another image.
- **Libraries.** A library given as a file, such as the archive an
  external build made, is hashed; one given as a flag (`-lz`), the C
  library and `libm` are named by the driver and its environment, Nix's
  wrapper flags and PATH, which with the flake's toolchains are store
  paths. `--toolchain path` takes the system's libraries by name, as its
  executables' measurements do.
- **Objects.** Each unit has an independent `object` manifest and a
  content-addressed `o` entry, published and SHA-checked with the same
  helpers as images. Its key includes assembly contents, assembler identity
  and environment, command flags and harness; neither the source path nor
  unit position is an input. On an image miss, only changed, missing or
  corrupt units are assembled. Every object is pinned under its stable
  `unit-N.o` name, so cache filenames never appear in ELF `STT_FILE`
  symbols. Entries use atomic publication without locks and the existing
  last-use eviction and inode accounting. A cached image makes no objects.
  `--code-bytes` reads the static sizes from the `code_sizes` entry; a miss
  after a cached link restores cached objects, assembling only unavailable
  units. `object` hit/made counters report per-unit reuse. BOLT’s
  `PROGRAM.relocs` is linked with `--emit-relocs` and is another image.
- **Downstream.** The run's `PROGRAM` is the same file it was before, so
  `executable_identity()` and every measurement keyed by it are the same:
  the cache changes how often bench.py links, not what runs.

### Reusing perf samples

A perf entry keeps every measurement of its key, the latest last. Its
samples stand for a new measurement only if the executable, inputs,
protocol (the harness code, events, repetitions, the interleaved order)
and machine (host, CPU
and microcode, kernel, core, governor, turbo, SMT) are the same, which the
key says, and the latest measurement was clean (`reusable_measurement()`):

- pinned to a core (`--core any` never is);
- known not disturbed: the other hardware thread of the core was busy for
  at most `DISTURBED` (5%) of every run, and every run was long enough for
  `/proc/stat` to tell; a run of a few ticks says nothing either way;
- on a quiet machine: a one-minute load average of at most 2.0 when it
  started, which allows for the benchmark measured just before.

Numbers that are compared were taken in turn. A program's executables of
different keys (its configurations and code offsets) are reused only all
together: every one's latest measurement must be clean, and all of them
must carry the same `session`, the id of the interleaved measurement that
wrote them. If one is stale, or they come from different sessions (main
measured beside one experiment, the other beside another), all of them
are measured again in turn and each entry appends its new measurement. A
program with a single key reuses its samples alone, as above.

Otherwise the run measures again and appends the new measurement; a
measurement under load is still a measurement of now. `--remeasure-perf`
measures again whatever the latest one was. These rules are deliberately
conservative: they cost a measurement where a sample might have been good
enough, never a stale number.

Old entries were directories, under kind names this version does not use
(`s_files`, `ll_files`, `perf_samples`, ...); no key of this version can
match them, and eviction removes them by age like any other.

## Eviction

Each run ends with a GC of the state (`bench_cache.collect_garbage()`,
`--no-gc` skips it): it removes, whole, every unit not used for
`--max-age` (30 days by default), then, as many as it takes to bring the
state under `--max-size`, first the work directories that no running
bench.py holds, the oldest first, then the least recently used of the
rest. The size limit defaults to 200 GiB, or less where the file system
has less room: the state may grow into the free space as far as it leaves
10% of the file system free. No work directory written within the last six
hours goes and nothing else used within the last day, whatever the limits,
so the size limit stops there. `--gc` runs one without benchmarks,
`--gc-dry-run` lists what it would remove with the bytes that frees,
`--state-usage` prints the size of the state by kind, with how long ago the
least and the most recently used of each were used.

- **Units.** An entry file; a directory entry (the compiler tree); a
  leftover temporary (a day after its last write); the suite build of one
  hash, while nobody holds its lock; a work directory, by the newest of its
  directories and files other than pins of entries; a toolchain link.
  Entries of older versions of bench.py, directories with a lock file each,
  go as units too, and so do directories a GC renamed away and did not
  finish deleting.
- **Size.** What the state takes on disk, each file once: a run's pins are
  hard links of entries, and the same IR may be linked into dozens of
  runs, so summing what each unit names would count it that many times
  and trip the limit far below it. `bench_cache.survey()` walks every unit
  and keys each file by its device and inode. A file an entry names
  counts for that entry; any other for the first work directory that names
  it; a work directory thus counts only what entries do not have, the
  objects and profiles it made; its executables are pins of image
  entries. Directories and symbolic links
  count for their unit.
- **Freed bytes.** Removing a unit frees a file's bytes only with its last
  name: the GC starts from each file's link count and takes off the names
  of every unit it removes, so an entry that a remaining run still links
  frees nothing. While the state is over the size limit, such an entry
  stays: removing its name would lose the entry and free nothing now.
  This is also why work directories go first: once a finished run is gone,
  the entries it linked free their bytes when they go.
- **Running runs.** bench.py holds an flock on `bench.lock` in its work
  directory for as long as it lives (`bench_cache.hold()`; the kernel
  releases it however the process ends, so nothing stale is left), and the
  GC takes that lock without waiting before it removes the directory, or
  keeps the directory. Work directories of older versions of bench.py have
  no lock; for them the six hours alone decide.
- **Last use.** Every use of an entry sets its modification time with
  `os.utime()` (`bench_cache.touch()`), one system call, unless that time
  is less than an hour old, so that a loop of hits writes no metadata. A
  directory's children change only while it is made, so its own time is
  free for this. Since a pin shares its entry's inode, it shares that time,
  set by any run's use; a work directory's last use leaves pins out. Access
  times are not used: relatime updates them once a day, noatime never. A
  state that is read-only, or another user's, still serves its entries;
  their use is then not recorded.
- **Safety.** No GC removes what a running process uses: everything it
  uses or makes is touched or written within the day, its work directory
  is locked, and what it has linked into it keeps its content when the
  entry's name goes. A directory is renamed away before it is deleted, so
  no reader sees part of one. Several GCs may run at once; what one
  removes, the others find gone.
- **Cost.** A GC walks the state, which takes a second or so for a state of
  a full comparison; there is no index to keep in step with the files.

## Timeouts

Local llpc compilation allows at least twice the common compile limit
(`COMPILE_TIMEOUT`, 1,800 s) for long units. Above that floor, the deadline
scales with the one-minute load average per CPU, up to eight times the
common limit. Remote compilation keeps its separate client and server
deadlines. The deadline policy is outside the assembly recipe fingerprint,
and assembly already in the cache is reused under its existing key.

A native run may take `RUN_TIMEOUT` (120 s), or ten times what the
program's first configuration took if that is more, stretched by the
machine's one-minute load average over its CPUs, up to eight times
(`run_limit()`): several suites at once slow a program well beyond its own
time. A run the limit cuts off is `TIMEOUT`, not `WRONG` or `RUN`, and its
message gives the load average and, on a busy machine, says "timeout under
load". Instruction profiling keeps its own limit of an hour.

## HTML reports and saved results

`--json PATH` keeps a run's results: per benchmark and configuration the
status, counters with their spread, static counts, code sizes and instruction
classes, with the command, CPU, toolchain, configurations, external suite
names (`external_suites`), `--lto` and `--pgo` record of the run. `--html
PATH` shows the same results as a page of exactly two Pivoette tables
(`<pivoette-table>`, each with a `<pivoette-editor>` above it):

- per suite, in order of name, the geometric means of each other
  configuration's cycles and Ir ratios to the first one's (other/first),
  drawn as a chart: a bar per build mode, a panel for cycles and one for
  Ir, the bars growing from 1 (`summary_bundle()`); the editor shows the
  same numbers as a table, with a total over all suites. The suite's
  lowest and highest workload ratio are measures too (`min`, `max`): the
  hover readout lists them, and a `min/max` checkbox above the chart draws
  them as whiskers across the bars (`RANGE_SCRIPT`, which sets the chart's
  `marks` through the element's `display`). It starts off, since the
  extremes stretch the axis and shorten the bars;
- every workload, one row per mode and workload (`workloads_bundle()`):
  mode, suite and name as an index, then the cycles and Ir ratios, a column
  of flags, the instructions ratio, and per configuration the counters, the
  static counts (instructions, `jmp`, `(%rsp)` accesses), the code sizes of
  `--code-bytes`, the compile time, then the status and the Ir profiler.

Cycles lead because they are what a change is for, and Ir follows as the
counter that explains them. Everything else, the instruction classes and
the functions of `--code-bytes` included, is in the terminal report, the
JSON and `bench_diff.py`: a page of two tables leaves sorting and filtering
to the reader. Both tables come from one list of rows, built in Python
(`workload_table()`), one field per value: `r1_cycles` is the first other
configuration's cycles ratio, `c0_Ir` the first configuration's Ir. A
saved page's editor offers every field, shown or not.

The ratios are drawn with Pivoette's `bar` renderer: a mini-bar from a
tick at 1, green to the right where the first configuration counts less,
orange to the left where it counts more, its number in ink within 1% of 1
(`FLAG_MARGIN`). The flags (Pivoette's `flags` renderer) say per workload
whether the first configuration is more than 1% slower or faster in cycles,
or in the first counter with a ratio where none has cycles; whether cycles
and Ir moved apart, each by more than 1%; whether the cycles of a
configuration's repetitions range over more than 1% of their mean (noisy);
whether a run was disturbed; whether a configuration failed. A chip's
tooltip says why, with the workload's own numbers. The workload table starts in the order of the
rows: the modes as they first appear, the suites by name, in each the worst
ratio for the first configuration first and workloads without one last. A
click on a header sorts by it, and the flags column sorts by the number of
flags.

The workload table is as tall as its rows (a bundle `height` of `none`)
and, through the page's CSS, as wide as its columns, so the page scrolls
and the table has no scroll bars of its own; its header scrolls away with
the rows. The editor opens on demand: each table reads as a plain table
until the Edit button above it is pressed, which shows the panel and turns on the table's own
controls. There the reader filters suites or modes, removes and adds
columns, pivots the workload table (and lists the summary's source rows),
and switches between table and chart.

Count columns use comma thousands separators through Pivoette's integer
formatter with the `en-US` locale; counters are shown in millions, scaled by
Pivoette, the scale in the header. Values stay numeric for sorting and
aggregation, and saved JSON is unchanged.

The page's look follows the compiler example of Pivoette's demo: no frame,
plain headers with one rule under the value columns, no zebra stripes (the
hovered row is highlighted), and the tables on the page's own background,
index columns and headers alike. The page sets that through the
`--pivoette-bg`, `--pivoette-index-bg` and `--pivoette-header-bg` inputs,
custom properties that reach into the tables' shadow roots; the ratio and
flag colours are Pivoette's own, in light and dark. The page follows the
system's colour scheme, and passes a viewer's explicit `data-theme` on the
root element (as the claude.ai artifact viewer sets it) to the tables
(`THEME_SCRIPT`).

A benchmark's suite is a column before its name: `llvm` for
llvm-test-suite, an external suite's own name, `local` for `.ll` files. The
name is the program's path in its suite: `SingleSource/Benchmarks/Misc/pi`,
`MultiSource/Benchmarks/Olden/bh`, the test's path in an external build
without the suite's name, the file's stem. The report in the terminal keeps
the short names of SingleSource programs (`Misc/pi`); the command line takes
either. Sorting, filtering and the editor see the whole name; a name wider
than its column shows its start, an ellipsis and its last component
(`SingleSource/Benchmarks/Pol…/gemm`), with the whole name as the cell's
tooltip and in what a copy of the cell takes. Pivoette has no hook for the
text of an index cell, and what the page draws over one is no custom
property, so a small script of the page shortens them (`NAME_SCRIPT`): it
adds a stylesheet to each table's shadow root and marks the cells of names
whenever the table renders rows, and the stylesheet draws the short name
over the cell. Pivoette sizes the column by the whole names, up to its own
limit.

The selection options choose which benchmarks run and have nothing to do
with these suites: `--set` names the benchmark list (`scripts/benchmarks.toml`
by default) and `--code-size` its SingleSource or MultiSource entries.

The page loads the library from PIVOETTE_ELEMENT on GitHub Pages, so it needs
the network to show anything. `--inline-pivoette[=SRC]` puts the library
into the page instead, fetched from PIVOETTE_ELEMENT or from SRC, a URL or a
file such as Pivoette's `dist-element/pivoette-element.js` (`pnpm
build:element` in a Pivoette checkout; a stale build lacks the renderers,
`header: 'plain'` and the `--pivoette-*` inputs the page uses); a download uses
Python's certificate store (`SSL_CERT_FILE` names another). Such a page loads
nothing from elsewhere and can be published as it is, for instance as a
claude.ai artifact: Pivoette bundles its React, and the page passes the
viewer's explicit `data-theme` on to the tables.

`--from-json RESULTS.json [--from-json MORE.json ...] --html PAGE` builds that
page from saved results alone: it compiles, runs and profiles nothing, needs
no toolchain and takes no benchmark names, and it always inlines the library
(`--inline-pivoette` chooses its source). Several files merge into one page,
the configurations in the order they first appear, the first file's first
configuration being the base. A file's build mode comes from its `lto` and
`pgo` records (`build_mode()`): `plain`, `ThinLTO`, `FullLTO`, `PGO`,
`PGO+ThinLTO`. A copy that kept only some fields, such as the Doom and Quake
files of a round, which leave the records out, takes them from the `--lto`
and `--pgo` options of its recorded command (`saved_build_mode()`). Results of different modes stay apart: the summary draws a
bar per mode, and with more than one mode the mode is the outer index of
the workload table. Results of the same mode,
benchmark and configuration combine: a counter takes the value of the later
file, static counts, code sizes and instruction classes come from the later
file that has them, and the first failure stays. A plain and a PGO+ThinLTO
round of several suites, each a counts and a timing file per mode, so give
one page. So a DynamoRIO run (`-e ''`) and a perf
run of the same programs give one page with Ir, cycles and instructions side
by side:

```sh
.venv/bin/python scripts/bench.py --from-json dr.json --from-json perf.json \
  --from-json spec.json --html round.html
```

Files of older runs work too. Fields a different version of bench.py wrote
are ignored or keep their defaults, and the profiles, which no report reads,
are dropped. Before `external_suites` was recorded, the names of external
suites come from the `--external` and `--external-flake` options of the
recorded command. An unnamed one is named after its build directory, which
the command does not show, so its benchmarks show as llvm SingleSource
programs.
`bench_diff.py --json` output is a list of rows, not results, and is refused.

## Instruction-class comparison

Start with executed instruction classes. They expose compiler-controlled
stack traffic, register copies and instruction selection on the paths that
actually run. Instruction counts are a guide, not cycles; confirm performance
with perf. Collect a summary alongside the usual checks and measurements:

```sh
.venv/bin/python scripts/bench.py -c base=llpc:WT_BASE -c new=llpc:WT_NEW \
  -c llc --profile-summary --summary-top 10 --exact -e '' \
  --json results.json --html results.html PROGRAM...
.venv/bin/python scripts/bench_diff.py dynamic STATE/work/run-XXXX \
  --a base --b new --llc llc --top 20 --exact --json classes.json
```

A configuration `LABEL=llpc[:PATH]@ARG@ARG...` passes options to cg_test.py,
part of the assembly key, so a default-off heuristic compares against the same
checkout without a second worktree:
`-c base=llpc -c exp=llpc@--regalloc-experiment=NAME`
(doc/regalloc.md, "Experiments").

`--profile-summary` implies `--profile`. The legacy `--callgrind-summary` and
`--callgrind` spellings remain aliases and use the selected profiler too.
Each benchmark/configuration gets
a TOTAL row and the top N functions by executed instructions (`--summary-top 0`
prints only totals). The columns are instructions, push/pop, rsp L/S/R, rbp
L/S/R, other L/S/R, mov/ext/xchg, zero, cmov/set, jcc T/F/?, jmp D/I, call D/I,
ret and fp. L/S/R means load/store/read-modify-write; D/I means direct/indirect;
T/F/? means taken/fallthrough/unrecorded. Wide class tables use k/M/G
abbreviations by default; `--exact` on either script prints those counts with
comma thousands separators. Other text counts, including delta lists, are
always exact with commas. JSON retains integer values regardless of `--exact`.

Every B - A instruction delta is followed by its signed percentage of A's
instructions in the same scope: the function on a function line, or all
compared programs for the totals. Stack, jump, class and opcode percentages
use that same **total instruction budget**, never A's count of the individual
class. This makes new classes comparable even when their old count was zero.
The totals include all functions of programs present in both configurations;
functions missing in one configuration are still listed separately. Opcode
histograms use the total for that same program set. Percentages have explicit
signs and one decimal; nonzero opcode impacts below 0.1% show `+<0.1%` or
`-<0.1%`. A zero baseline instruction total gives `n/a`, including zero-to-zero
comparisons. The B/A ratios remain available for the three header metrics.
In the llc-gap section, llc is the baseline instead of A. Static comparisons
use the same definitions with each instruction weighted one. Classes overlap,
so their impact percentages need not sum to the instruction delta.
The JSON `instruction_summary` includes exact totals and every function,
including lea/vector and unknown-memory categories; HTML adds a totals pivot.
`bench_diff.py --json` emits flat rows keyed by config, benchmark, scope and
function, readable with DuckDB's `read_json_auto`. All categories use the same
classifier in `scripts/asm_summary.py` for static and executed counts.

Definitions and limits:

- Memory categories count explicit memory operands by their base register:
  rsp/esp, rbp/ebp, or other. They are addressing counts, not proven spills.
  A base-plus-index address counts under its base; rbp used only as an index
  is not rbp-relative. `fp` is a display heuristic for rbp data accesses or
  adjacent `push %rbp; mov %rsp,%rbp`, and never changes categorization.
- Moves into memory are stores; memory sources are loads. Memory-destination
  integer ALU operations and xchg/cmpxchg/xadd are RMW. Explicit read-only
  compare/test/bit-test families (`cmp`, `test`, `bt`, SSE/AVX comparisons,
  ptest/vptest) are loads, including immediate/register against memory.
  Lea, nop and prefetch do not count as data memory traffic. Implicit
  push/pop/call/ret stack accesses are excluded; string operations count
  implicit accesses once per profiler instruction count, without multiplying
  REP again. Unclassified destinations are `*_unknown`, never guessed stores.
- `moves` counts register copies; sign/zero extensions are `extensions`.
  Register xchg is separate; memory xchg counts as RMW. Equal-source integer
  xor/sub and unmasked vector xor forms count as `zeroing`, not moves.
  `vector` includes scalar SSE using xmm registers, not only packed SIMD.
- Counts cover executable code sections, excluding shared libraries. Thus the
  instruction total can be smaller than the overall profiler Ir counter.
  Categories overlap and must not be summed to reconstruct that total.
  Profiler repetition semantics and instrumentation are not hardware events.

Callgrind now records `--collect-jumps=yes` with `--dump-instr=yes`. The existing
instruction parser reads `jcnd=taken/executed target` associations and the
[documented format](https://valgrind.org/docs/manual/cl-format.html)
`jcnd=executed taken target`. Both attach to the following source-position
row, whose position compression is decoded normally. `calls` and `jump`
association rows contribute no exclusive Ir. Process manifests combine only
contributing benchmark-image segments, excluding inherited fork counters and
helper exec images. Profile/cache versions change with jump collection. New raw profiles carry
`desc: bench.collect-jumps=yes`: Valgrind omits zero-followed arcs, so for
these profiles fallthrough is exclusive Ir minus summed taken counts. This
also covers never-taken branches and zero-taken contexts of a shared address.
Older cached profiles remain readable: missing branch data is shown as `?`,
not invented not-taken counts. DuckDB `instructions` gains nullable `taken`
and `fallthrough`; new operands are AT&T and `syntax='att'`. Existing rows
retain `syntax='intel'`, so queries mixing syntax must filter that column.
`size`, the encoded length (see "Code size"), is NULL in rows from before it.

`bench_diff.py dynamic` reads cached profiles/executables, reusing bench.py's
instruction-row cache; it never executes the workload. `--state` overrides
the cache location inferred as RUN_DIR/../.. for moved runs. Repeat `--b` to
compare several configurations to `--a`; without `--b`, dynamic mode compares
all other non-llc configurations (or llc when it is the sole alternative).
It ranks common functions by the absolute change in executed instructions,
prints category deltas and optional llc distances, and lists symbols present
in only one configuration separately. Inlining can move work between symbols;
a symbol match is not a claim of equivalent function boundaries. Duplicate
local symbols aggregate dynamically because objdump does not retain their
translation-unit identity. Missing program profiles are reported separately.

For GCC comparisons, `--normalize-functions` (also in `run` and `compile`)
strips trailing `.constprop.N`, `.isra.N`, `.part.N` and `.cold[.N]` suffixes,
including chains, and sums the parent, its clones and its cold fragments.
Static comparisons group within each unit before qualifying duplicate local
symbols. Dynamic comparisons retain objdump's aggregation of duplicate locals.
Counts, opcode histograms and executed bytes are summed in the report and
JSON; the cached profiles and assembly remain unchanged. Grouping names does
not prove the functions do the same work: specialization, inlining and other
middle-end choices can change boundaries. Inspect the original symbols and
assembly, and omit those gaps from backend gain estimates. For example:

```sh
.venv/bin/python scripts/bench_diff.py dynamic STATE/work/run-XXXX \
  --a llpc --b gcc --llc llc --normalize-functions --json gcc-functions.json
```

Static comparison is the secondary form, useful before running a workload:

```sh
.venv/bin/python scripts/bench.py --no-run \
  -c base=llpc:WT_BASE -c new=llpc:WT_NEW -c llc PROGRAM...
.venv/bin/python scripts/bench_diff.py run ~/llparse_bench_state/work/run-XXXX --exact
.venv/bin/python scripts/bench_diff.py compile -c base=WT_BASE \
  -c new=WT_NEW --llc test/x86/frame_layout/
```

These preserve the former comparison tool's `run` and `compile` modes and
opcode deltas, adding the shared categories with each instruction weighted
one. `compile` also accepts individual `.ll` files and `@LISTFILE` inputs.
Static assembly excludes padding variants and qualifies duplicate symbols by
unit name. Static counts say nothing about execution frequency. Comparing
commits still needs checkouts with generated tables (`make generated`).

### Basic-block cycle attribution

Use [block cycle analysis](block_cycles.md) when a cycle gap survives
placement controls and instruction counts only narrow it to a function.
`scripts/block_cycles.py` records timed branch stacks on an Intel P-core
and compares linked images at the level of blocks and fallthrough runs.

### DynamoRIO profiling

DynamoRIO is the default instruction profiler. `--profile`, empty perf events
(`-e ''`), `--profile-summary` and `--instruction-db` select it unless
`--profiler callgrind` or `--profiler bolt` is given. The legacy `--callgrind`
and `--callgrind-summary` aliases do not force Callgrind. Perf-only invocations
still run no instruction profiler.

First use builds the root flake's `dynamorio` package with Nix on x86-64
Linux, once per state directory ("Toolchain"). Enable Nix flakes and
`nix-command`; a suite's dev shell need not package DynamoRIO. The profiler
has its own pinned runtime and client, on its own nixpkgs revision,
independent of suite flakes, the tables and the compilers. `nix develop
.#dynamorio` supplies the tools for client development, including Valgrind
for explicit Callgrind runs.
Unavailable Nix/builds produce SETUP failures naming `--profiler callgrind`;
that alternative requires Valgrind in PATH. Policy rejections fail as
DYNAMORIO with the same explicit alternative, rather than silently changing
the counting convention between workloads or publishing partial profiles.
Callgrind has its own process limits, described above.

The profile key contains the runtime version, Nix store path, client binary
hash, instrumentation options, CPU identity and the usual workload identity.
Profiler cache namespaces are separate; changing the default never reuses a
Callgrind profile as a DynamoRIO result. Client changes invalidate DynamoRIO
keys through the binary hash; historical Callgrind profiles remain readable.

DynamoRIO writes `PROGRAM.dynamorio` manifests and annotated disassembly.
`PROGRAM.profile` points to the selected profiler, and the shared instruction
CSV feeds `asm_summary.py`, `bench_diff.py dynamic`, HTML summaries and
DuckDB. Reports label the profiler; historical DuckDB entries are labelled
Callgrind. `Ir` covers all process images and shared objects. Instruction
rows cover only the benchmark executable; other exec images are retained
in manifest totals but are not paired against the parent's objdump.
DynamoRIO manifests also separate each image's main and shared-object totals.

Fork children reset inherited counters. Disjoint pre-exec segments cover
execve, execveat and failed exec attempts without libc wrapper interception.
Ordinary threads use atomic counters. Exec with live sibling threads fails
explicitly; programs must wait for children and propagate child failures.
Unexpected root exits and fatal signals are rejected before cache publication.
The validated process protocol is libc fork followed by execve. vfork and
posix_spawn paths using CLONE_VFORK are rejected before the syscall. Other
raw clone-based process creation is outside this supported protocol.
Background children must not outlive the benchmark.

Policy rejections are written both to stderr and to per-process/thread
`counts.PID.TID.error` sidecars beside the raw segments. The driver checks
these before checking the root exit status or publishing any profile. Each
diagnostic names the reason, PID, TID, executable image, syscall name/number
and clone flags (where applicable). This remains visible when the program
closes or redirects stderr, or a parent ignores a rejected child's status.
For example, unix-smail redirects stderr before `popen`; libc's shared-memory
`vfork`/`posix_spawn` path is deliberately rejected, not counted as an
ordinary fork. Resetting a shared child's inherited counters would also
modify the parent's counters, so accepting that path needs a separately
validated protocol. `--profiler callgrind` is an alternative to try, not a
guarantee of support: its process probe can also reject libc-internal forks
that bypass `pthread_atfork`. Such workloads remain profiling coverage gaps
even when their native correctness checks pass. No partial counts are cached.

REP is counted as one machine instruction, whereas Callgrind counts its VEX
loop iterations. Whole-process totals also reflect profiler-dependent loader
and library paths, so use executable function rows for compiler comparisons.

Callgrind now uses `--skip-plt=no`: PLT instructions keep their own costs
instead of increasing the calling instruction's count. This changes the
profile cache key. Callgrind can still put init/fini/PLT addresses in its
unknown object. The reader recovers these rows when direct PLT calls prove
a unique load bias, or the ELF executable type proves fixed addresses.
Ambiguous mappings and legacy PLT propagation retain
the original scope. DynamoRIO records their module offsets directly.
The comparison tool preserves and identifies remaining differences and REP rows,
and fails on unexplained differences or mismatched executable identities:

```sh
python scripts/profile_compare.py --out /tmp/profiles -- \
  --external-flake function=~/dev/compilerbench/function -c llc --march x86-64-v3 \
  function/fib/test
# Or compare existing runs without executing them again:
python scripts/profile_compare.py --out /tmp/comparison \
  --callgrind-run callgrind.json --dynamorio-run dynamorio.json
```

See `tools/dynamorio/README.md` for packaging and raw-format details, and
`doc/benchmark_log.md` for accuracy and speed evidence. AVX-512 requires host
hardware support; DynamoRIO's decoder does not emulate unsupported hardware.

The pinned runtime follows successful execve, but not successful execveat.
Failed execveat attempts are still segmented correctly. A missing terminal
process segment rejects a successful execveat run instead of publishing a
partial profile; fexecve implementations using execveat have the same limit.
This is an explicit compatibility limit until upstream execveat following
is available. Ordinary exec-family libc wrappers that reach execve work.

### Archived ratio history

`scripts/ratio_history.py` collects saved llpc/llc cycle and executed-instruction
comparisons from `~/bench_reports_keep` and dated entries in
`doc/benchmark_log.md`. It writes `ratio_history/ratios.json`, `ratios.csv`,
`coverage.md`, and `ratio_history.html`. It reads summary files only and does
not open benchmark state, compiler inputs, assembly, or raw profiler files.

The embedded-data page provides a workload/run pivot and a timeline. Filters
keep machines, compiler configurations, build modes and toolchains distinct;
the parity heatmap and timeline use geometric means. The timeline can restrict
suite comparisons to common workloads. Its run-window control limits the
initial view, with the full history available through the filters. The page
loads pinned jQuery, jQuery UI and PivotTable.js releases from a CDN; publication
is a separate step.

Ratios always mean llpc divided by llc. Process Ir, image instruction counts
and per-function counts have separate scopes; hardware retired instructions
are not substituted for profiler Ir. Failed checks retain their statuses and
have no ratios. Dates record their provenance, and file modification times
are labelled as archive timestamps rather than measurement dates. Unknown
metadata and unsupported formats appear in the coverage report. Duplicate
exports prefer complete paired measurements. Workload-name aliases live in
the script and reuse the benchmark catalog for flattened archive names.

## Compilation server

Set `LLPC_SERVER=http://127.0.0.1:8765` to compile llpc configurations with
`cg_server.py`. The service must match the configuration's compiler content
hash; mismatches abort. Its Python identity and settings enter assembly cache
keys. See [compilation_server.md](compilation_server.md) for startup, direct
client usage and the snapshot/identity protocol.

For multiple pristine revisions, run `cg_mux.py` at that address. It creates
and builds detached worktrees, shares one global job limit, and retires idle
LRU revisions under a replacement cooldown. `LLPC_REMOTE_FALLBACK=local` permits
local compilation on admission rejection, using the local compiler's cache key.
