# Benchmarking with profile-guided IR

`scripts/bench.py --pgo` compares llpc with llc on IR that clang
optimized with a profile. The profile comes from a training run of the
program built by clang alone, instrumented. Both backends then compile the
same profile-annotated IR, so the comparison stays one of code generators,
as without a profile:

- Everything the middle end does with the profile is shared, before
  either backend sees the IR:
  - inlining;
  - indirect-call promotion;
  - the specialization of `memcpy` sizes;
  - unrolling and vectorization decisions;
  - `cold` on functions that never ran.
- The backends differ in what they do with the profile's traces in the IR.

PGO numbers are for llpc against llc only. No claim of PGO against no PGO
rests on them, so a program with a single input may train on the input it
is measured with. Such a program is flagged in every report. Where a suite
has separate training inputs, training uses them. PGO is never on by
default, and `--pgo` runs the profile-guided configurations only, with no
implicit non-PGO baseline: whoever runs it says what runs. `-c gcc` is
refused with `--pgo`, as GCC has profiles of its own.

## The profile

IR-level instrumentation (`-fprofile-generate`), the profile LLVM optimizes
best with:

- It counts every edge exactly at a fixed point of the pipeline, before
  inlining.
- It is deterministic: the same build and input give a byte-identical
  `.profdata`.
- It needs nothing beyond the root flake's toolchain: `clang`,
  `llvm-profdata` and the profile runtime `libclang_rt.profile` are all in
  bench-llvm23.

The other kinds:

- Context-sensitive instrumentation (`-fcs-profile-generate`) needs a
  second instrumented build and training run on top. It is a possible later
  comparison (see "What is left").
- Sampled profiles (perf with `llvm-profgen`) differ from run to run, so
  they cannot key a cache entry by content, and they depend on the
  machine's branch recording.
- Frontend instrumentation (`-fprofile-instr-generate`) serves coverage.

### Training

The training build is the build that uses the profile, made by
`pgo_trainer()`'s choice: `_pgo_train()` for a test-suite program without
LTO, `_pgo_train_runs()` for every other, which builds once without LTO or
with `--lto thin` or `full` (`_pgo_instrumented()`) and runs every training
run of the program with that build. The two build alike without LTO; a unit
test holds them to the same commands, and `_pgo_train()` keeps its own copy
only because its code keys the test suite's profiles.
It differs from the profile-use build in two things only: it generates the
profile (`PGO_INSTRUMENT`) where that build uses it (`-fprofile-use=`), and
it keeps the suite's `-w`, where the profile-use compile asks for the
diagnostics about the profile (see "Use"). Neither changes the code before
instrumentation. For each program:

1. Compile every unit with the flags of its IR plus `PGO_INSTRUMENT`
   (`-fprofile-generate -fprofile-update=atomic`). The flags are the
   suite's flags, `-march` and the unit's own flags, and the source path is
   the same, so the CFG hashes and the names of internal functions match
   the profile-use compile. With LTO the command is `_lto_ir()`'s pre-link
   compile to bitcode, with `-flto=thin` or `-flto`.
2. Link:
   - **Without LTO,** the objects with `-fprofile-generate` and the
     program's libraries.
   - **With LTO** (`_pgo_lto_instrumented()`), `llvm-lto2 run` with the
     options and symbol resolutions of the profile-use build
     (`LTO_OPTIONS`, `lto_resolutions()`), through code generation instead
     of stopping before it. The objects it writes, `out.0` for full LTO and
     `out.1` to `out.N` for ThinLTO, are linked as those without LTO are.
     `pgo_lto_resolutions()` also keeps the instrumented bitcode's
     `__llvm_profile_*` definitions visible, as a linker does for symbols
     the profile runtime refers to: `__llvm_profile_raw_version` tells the
     runtime that the profile is an IR-level one. The profile-use bitcode
     has none of them, so its resolutions are the same.
3. Run the result on its training input:
   - in a private copy of its runtime directory;
   - under `setarch -R`, so that a program hashing addresses counts the
     same each run;
   - with `LLVM_PROFILE_FILE=raw/%m-%p.profraw`, one raw profile per
     process and module.
4. Check the output against the training input's reference output, as a
   measured run is checked.
5. Merge the raw profiles in name order with `llvm-profdata merge
   --num-threads=1`.

IR instrumentation runs in the pre-link pipeline before any inlining, and
a counter inlined into another module still counts the function it came
from, so a training build with LTO should give the profile the one without
LTO gives. Training in the use build's mode makes that hold by
construction instead of by this argument.

The LTO link runs `llvm-lto2` rather than the clang driver with an LTO
linker. The toolchain has neither lld nor the gold plugin, and adding one
to bench-llvm23 would change its store path, which every IR key hashes
through the compilers' `PATH`. `llvm-lto2` is the LTO library lld drives,
and it gets exactly the options and resolutions of the profile-use build.

Atomic counter updates keep threads from losing counts. They cost training
time only.

### Use

- **Without LTO:** `_pgo_unit_ir()` compiles each unit as `_unit_ir()`
  does, adding `-fprofile-use=PROFILE`.
- **With `--lto thin` or `full`:** `_lto_ir()` adds the same flag to the
  pre-link `-flto` compiles. `llvm-lto2` then runs as without a profile
  (doc/bench_lto.md); its import and inlining decisions follow the profile
  through the summaries.

Each mode uses the profile its own training build made (see "Training").
LLVM instruments and annotates at the same point of the per-module and the
LTO pre-link pipelines, before inlining, and the profile-use compiles report
no hash mismatches in any mode.

The profile-use compile replaces the suite's `-w` with
`-Wno-everything -Wbackend-plugin -mllvm -pgo-warn-missing-function`
(`PGO_SUITE_FLAGS`). `-w` silences the two diagnostics that tell a profile
does not fit:

- `function control flow change detected (hash mismatch)`: the function
  changed since training;
- `no profile data available for function`: the training build did not
  have the function.

`pgo_annotate_ir()` counts them and records the counts as the first line
of the IR entry, `; bench.py --pgo: N hash mismatches, M functions without
profile`. A cached entry therefore still tells them. The JSON and the
reports show them per program.

## Training inputs

`pgo_train` in a `scripts/benchmarks.toml` entry, or `--pgo-train-input`
for every selected program, chooses the input:

| Value | Training input |
|---|---|
| `auto` (default) | `small` where the program has one, else `same` |
| `small` | the input of the suite configured with `SMALL_PROBLEM_SIZE`; an error where there is none |
| `same` | the measured input itself, flagged |

The llvm-test-suite selects smaller inputs with `SMALL_PROBLEM_SIZE`.
`pgo_small_build()` configures a second suite build for that, a directory
entry beside the normal one, under its own lock. Two things about it:

- Its compile commands are never used. `cmake/modules/TestSuite.cmake`
  adds `-DSMALL_PROBLEM_SIZE` to every compile there, which would make
  another program.
- Training uses the small build's lit test of the program, which has other
  arguments, stdin or reference. Its setup step generates the input there:
  sqlite3's `smalltest.tcl` instead of `speedtest.tcl`.

`small` applies only where both hold:

- the lit test differs from the normal configuration's
  (`pgo_small_test()`);
- no source next to the program's units tests the macro
  (`pgo_sources_test_small()`);
- the small build compiles the same units with the same flags, apart from
  the macro and the paths into its own build directory
  (`pgo_small_units_differ()`). A `CMakeLists.txt` can add its own flags
  under `if(SMALL_PROBLEM_SIZE)`: the Polybench programs `-DSMALL_DATASET`,
  which shrinks their arrays, and Obsequi `-DHASHCODEBITS=15` instead of
  23. Their small reference outputs belong to those programs, and a
  training run of the normal build fails its check against them.

Otherwise the small configuration compiles different code, whose profile
would not match.

Programs without a small input train on their measured input:

- SingleSource programs, which have no lit test unless `suite_settings`;
- programs whose small input is a different compile;
- programs whose small configuration runs them the same way.

The suite's own PGO mode (`TEST_SUITE_PROFILE_GENERATE`) trains on the
measured run line as well; bench.py does not use it.

### External suites

An external workload (doc/bench.md, "External suites") chooses with
`pgo_train` among its `.test` file's `BENCH:` lines, or in the suite's
`bench.toml`:

| Value | Training input |
|---|---|
| `auto` (default) | the training workload `pgo_train` named, else `same` |
| `same` | the measured input itself, flagged |
| `"NAME.test"` or a list of them | `.test` files beside the workload, its training workloads; `auto` then means them |

A training workload is an ordinary `.test` file: its RUN line, its
verification and its runtime directory work as for a measured workload,
and the training run is checked against its references. It is usually
`skipped`, so that a selection never measures it. `pgo_external_training()`
requires that it runs the same executable, the same units, and gives each
training workload a private runtime copy. One instrumented build runs them
all, and their raw profiles merge into one. All workloads of an executable
that name the same training workloads train once (`pgo_training_identity()`)
and share the profile and with it the IR.

The list may name the measured workload itself, as SPEC's train inputs do
for their own workloads. Such a workload counts as trained on its measured
input, as `same` does: `train_equals_measure` in the JSON and the report's
note. `small` is an error for an external workload, and
`--pgo-train-input same` trains every workload on its own input. The
JSON's `train` is `workload`, with `train_workloads` naming them.

What each suite trains on is in "Suites" below.

### Suites

The compilerbench suites (branch `claude_3_pgo_train` there) name their
training workloads as follows; each suite's README has the details.

| Suite | Training | Measured |
|---|---|---|
| SPEC CPU2006 (redistributable) | every `train` input of the program (`spec_pgo_train()`) | `test.` (quick) or `ref.` inputs, which training never sees; a `train` input is flagged |
| zstd, zlib, bzip2, xz | `pgo-train.test`: the measured operations over the three Canterbury large files and Silesia's `ooffice`, `sao` and `xml` | the workloads as they are, which keep nine Silesia files training never sees |
| OpenSSL libcrypto | `pgo-train-MODE.test`, one per mode that takes input, over the same part of the corpus; the fixed-work `ecdh`, `x25519` and `modexp` name themselves and are flagged | the workloads as they are |
| CPython | `pgo-train.test`: `test.libregrtest.pgo.PGO_TESTS` through unittest in the interpreter's process (regrtest needs `subprocess`, which this static build lacks); 11 of the 43 modules import in this build | the pyperformance kernels |
| the first noncommercial game suite | one of its three demos alone, at both measured screen sizes (a new driver option) | the demos as they are, two of them never seen |
| the second noncommercial game suite | both workloads, since its data has one demo; both are flagged | the demos as they are |

All workloads of a suite name the same training workloads, so a suite's
executable trains once and its workloads share one profile and one IR.
A suite or workload without `pgo_train` trains each workload on its
measured input, flagged.

## Options

- `--pgo off` (the default), `--pgo train`, or `--pgo path:FILE.profdata`
  to compile with a given profile without training. It applies to every
  program and configuration of the run and composes with `--lto`.
- `--pgo-train-input {auto,small,same}` overrides every program's
  `pgo_train`.
- `--pgo-check-determinism` trains twice, fails the program if the
  profiles differ, and replaces the cached profile. The second training
  runs in fresh runtime copies at the same paths: a run may change its
  files, and the next would then take another path through the program.
  456.hmmer leaves the file it writes and removes it first the next time.

## Cache keys

The cache follows doc/bench.md, "Cache keys": one file per entry, no
locks, and the shared default state. `--state` is never needed.

- **`<h>.profdata`**, one per program and training input
  (`pgo_profile_key()`). The key holds:
  - the suite IR key's fields (suite, commit, flags, `-march`, CPU,
    clang's environment), or for an external program those of
    `external_ir_base()`: the build and the contents of every unit's
    source and headers instead of the suite and its commit;
  - the instrumentation flags and the compilers;
  - every unit's source and flags;
  - the libraries;
  - the training input: `small`, `same` or `workload`, the arguments, stdin, the
    runtime directory's name and the contents of its files, and the
    environment it runs in, for each of several training runs under
    `runs`. An external training run reads its private runtime copy, below
    the run's `work/run-*` directory, whose name is random; its arguments
    and environment name that copy by the directory it copies, as the
    runtime key of a measurement does (`origin_paths()`). Two runs that
    train the same program on the same input share the key, and the
    profile is trained once, not once per run;
  - `setarch -R`;
  - `llvm-profdata`;
  - the harness code of the trainer, `_pgo_train()` or `_pgo_train_runs()`;
  - with `--lto thin` or `full`, the LTO mode, `LTO_OPTIONS`,
    `LTO_EXPORTED` and `llvm-lto2`. A test-suite program's profile trained
    without LTO keeps the key it had before other builds trained, so its
    entries stay valid.
  The instrumented executable is not an entry. It is built and run only on
  a miss, under `work/run-*/pgo/PROGRAM/`, and the profile is pinned there
  as `train.profdata`.
- **Profile-annotated IR:** `<h>.ll`, keyed as the plain IR plus the
  profile's SHA-256 and the profile-use flags (`pgo_ir_key()`). It is
  keyed by contents, not path, so a profile given with `path:` that equals
  a trained one shares the IR. Plain IR keys are unchanged.
- **Downstream:** the assembly, perf and profiler entries are keyed by IR
  contents and executable identity, so they need nothing new. Profile-guided
  and plain IR never share them.

A source change changes the commit and the unit keys, so the program
retrains: a stale trained profile cannot be used. A profile given with
`path:` can be stale; its hash mismatches show it.

## Reports

- **JSON:** a `pgo` record when `--pgo` is on (`pgo_json()`):
  - the mode, `"instrumentation": "ir"`, and the instrumentation and use
    flags;
  - per program: the training input (`small`, `same`, `path`),
    `train_equals_measure`, the profile's SHA-256, `llvm-profdata show`'s
    totals (functions, largest function count, total count), and the hash
    mismatches and unprofiled functions of the profile-use compile.
- **Terminal and HTML:** both say that the IR is profile-guided. They name
  the programs trained on their measured input and those with hash
  mismatches (`pgo_notes()`). The HTML page carries `PGO (MODE)` in its
  subtitle.
- **`--from-json`:** keeps the records, merging the programs of several
  files.
- **Ratios:** the llpc/llc ratios are those of the same profile-guided IR.

## Failures

A failure affects only its program, which reports `SETUP` with the reason:

- an external program has a unit that is not C or C++ source, such as an
  assembly file, which cannot be instrumented (`whole_program_refusal()`);
- the instrumented build fails;
- the training run fails its check, crashes or times out;
- it writes no profile, as with `abort()`, `_exit()` or a signal;
- `--pgo-check-determinism` finds different profiles.

## What llpc reads from the profile

llpc already consumes `!prof` branch weights (doc/branch_probability.md):
the metadata heuristic comes first in the chain, and the weights become
the blocks' successor probabilities at the transfer to MIR. The switch
lowering and the branch split take them too. A select keeps its weights
as probabilities marked `profiled`, and one they give more than 99% to one
side becomes a branch (doc/isel.md, "Select diamonds"), as CodeGenPrepare
makes one for llc. `!irr_loop` header weights
become the blocks' `irr_loop_weight`, which block frequencies hold fixed in
the large irreducible regions they approximate (analysis/README.md). What
profile-guided IR adds beyond that is dropped at the transfer for now:

- `!prof function_entry_count` on functions;
- the `ProfileSummary` module flag.

llc uses both:

- it puts functions into `.text.hot.` and `.text.unlikely.`
  (CodeGenPrepare's section prefixes);
- it optimizes cold code for size.

Carrying them into MIR and matching llc's sections is the next stage.
The surpass-LLVM ideas beyond that are in TODO.md.

## What is left

1. **Profile hotness in llpc:**
   - entry counts and the summary in MIR;
   - hot and cold thresholds as ProfileSummaryInfo computes them;
   - `.text.hot.` and `.text.unlikely.` sections as llc gives them;
   - a size policy for cold code;
   - a look at the frequency cap of `BlockFrequencyInfo.bounded_weight()`
     under real counts;
   - the rules tuned on the static estimates.
2. **External suites:** the function suite (`compilerbench/function`), whose
   kernels have train inputs like SPEC's, names none yet; CPython's
   training would cover more of its PGO set with the extension modules its
   build leaves out, which would change the measured interpreter.
3. **Possibly:** context-sensitive profiles (`--pgo cs-train`), and named
   variants that put programs with and without a profile in one report, as
   doc/bench_lto.md plans for LTO modes.
