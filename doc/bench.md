# Benchmark harness

`scripts/bench.py --help` describes selection, configurations, cached artifacts
and reports. Use your own `--state` directory for experiments; several runs
can share one, with per-entry cache locks and private `work/run-*` directories.
Only fresh perf measurements take `perf.lock`. Callgrind, compilation,
`--no-run` and cache hits do not take it. Shared CMake/input setup has its own
lock; `ll_files` is an atomic link to immutable inputs. Delete old work runs
to reclaim space without removing reusable `data/` entries.

`--instruction-db` needs duckdb, from the `bench` dependency group (`uv run
--group bench`), which uv installs into the project's `.venv`; `uv sync`
takes it out again. Outside a Nix shell its library may not find
`libstdc++`; test_bench.py then skips the database test.

For instruction counts without cycle timing:

```sh
nice -n 19 taskset -c 4-15 .venv/bin/python scripts/bench.py \
  --state ~/my_bench_state --callgrind -e '' PROGRAM
```

Use a quiet machine for perf. Instruction counts do not predict the latency
of gathers, masked memory or dependency chains; measure cycles separately.

## Processes and threads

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
and JSON. Compilation, checks and Callgrind retain the launch affinity and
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

## Instruction-only runs and named variants

`-e ''` disables perf and implies `--callgrind`, so it reports `Ir` rather
than only static counts. `--no-run` suppresses both measurements while
retaining build/output checks. An explicit `--callgrind` profiles every
successfully checked input, including entries with `timed = false`; that
setting only suppresses perf. Console, HTML and JSON retain those Ir counts.

A source path selects all configured variants of that source. To select only
the larger timed variant, use its displayed argument name, for example
`bigfib@th_75000`; the `@` suffix joins arguments with underscores. Exact full
names and final path components take precedence over substring matches.

## Cache keys

Measurements are keyed by what decides them, so that checkouts, state
directories and shells share them where nothing that runs differs.

- **The llpc compiler.** llpc assembly is keyed by the content of the
  compiler, not by a commit (`compiler_files()`): the tracked files of its
  packages and `cg_test.py`, without docs, READMEs or test trees, the
  generated tables of `x86/gen` (ignored by git, but what the code reads),
  and the interpreter. A commit that changes docs, tests or scripts alone,
  or the same code in another checkout, reuses the assembly; regenerated
  tables do not. At the start of a run each llpc configuration's compiler
  is copied into the state under that hash (`snapshot_compiler()`,
  `data/*.llpc_source`) and compiled from there, so editing the checkout
  while a run goes on reaches none of its builds.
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
- **Executable identity.** Perf, callgrind, their annotations and the
  instruction database key the executable by `executable_identity()`: its
  entry point, every section the loader maps (code, data, `.interp`,
  `.dynamic` with NEEDED and RUNPATH) with its address, and the symbol
  table and its names, from which callgrind and objdump name functions. The
  file layout, `.comment`, debug sections and a build-id note are not part
  of it. An llc and an llpc build whose code and symbols are the same share
  measurements; any difference in what runs, an address included, does not.
  A file that is not an ELF executable hashes whole.
- **Environment.** Compiler keys hash the variables that configure the
  compilers (`tool_environment()`: Nix's wrapper flags, PATH, the
  interpreter settings llpc runs under). The rest of a shell's environment
  differs between sessions: the per-shell temporary directory, terminal and
  agent identifiers, the checkout as `PWD` and `out`. Benchmarks run in a
  fixed environment (`BENCHMARK_ENV`: PATH, HOME, user, locale, time zone),
  as lit runs the suite's tests, and their keys hash it: a program's run,
  where its stack starts included, depends on its environment's size.
- **Runtime directory.** A program runs in a copy of its directory under the
  state, named as the original; the key names the directory and hashes its
  files, not where the original or the state is.

Old entries were keyed by the whole executable and the whole environment
under the field `exe`; the new keys name `executable`, so no old entry can
match a new key. Old entries are never read again; delete `data/` entries
to reclaim their space.

## Timeouts

A native run may take `RUN_TIMEOUT` (120 s), or ten times what the
program's first configuration took if that is more, stretched by the
machine's one-minute load average over its CPUs, up to eight times
(`run_limit()`): several suites at once slow a program well beyond its own
time. A run the limit cuts off is `TIMEOUT`, not `WRONG` or `RUN`, and its
message gives the load average and, on a busy machine, says "timeout under
load". Callgrind keeps its own limit of an hour.

## Static A/B comparison

`scripts/static_diff.py` counts the instructions, `(%rsp)` accesses and
`jmp`s of every function in two configurations' assembly and ranks the
functions by how much the second differs from the first, with an opcode
histogram delta and, where llc's assembly is at hand, each function's gap
to llc. It reads the assembly of a `bench.py` run, whose `--no-run` build
of a program set is enough:

```sh
.venv/bin/python scripts/bench.py --state ~/my_bench_state --no-run \
  -c base=llpc:WT_BASE -c new=llpc:WT_NEW -c llc PROGRAM...
.venv/bin/python scripts/static_diff.py run ~/my_bench_state/work/run-XXXX
```

or compiles IR files, directories of them or an `@LISTFILE` with each
checkout's `cg_test.py`, and llc with `--llc`, without the suite:

```sh
.venv/bin/python scripts/static_diff.py compile -c base=WT_BASE \
  -c new=WT_NEW --llc test/x86/frame_layout/
```

Static counts say nothing about how often code runs: a change that moves a
hot loop by one instruction can matter more than a hundred cold functions
(7zip's 18% more instructions than llc cost it 0.7% executed;
doc/benchmark_log.md). Use the ranking to find what changed, and callgrind
or perf to decide whether it matters.

The tool is separate from `bench.py`: it only reads assembly, which a bench
run, a test capture or a hand-made worktree all produce, and needs none of
the harness's suite setup, caching or measurement; `bench.py`'s own static
summary stays the per-program total. Comparing two commits still needs two
checkouts with their generated tables (`git worktree add --detach REV`,
then copy `x86/gen` and `asm2mir/gen` or run `make generated`). Letting
`bench.py -c NAME=llpc@REV` create and cache such checkouts itself is left
to do; until then remove the worktrees after use.
