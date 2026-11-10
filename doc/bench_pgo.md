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

For each program `_pgo_train()` does the following:

1. Compile every unit with the flags of its IR plus `PGO_INSTRUMENT`
   (`-fprofile-generate -fprofile-update=atomic`). The flags are the
   suite's flags, `-march` and the unit's own flags, and the source path is
   the same, so the CFG hashes and the names of internal functions match
   the profile-use compile.
2. Link the units with `-fprofile-generate` and the program's libraries.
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

Atomic counter updates keep threads from losing counts. They cost training
time only.

### Use

- **Without LTO:** `_pgo_unit_ir()` compiles each unit as `_unit_ir()`
  does, adding `-fprofile-use=PROFILE`.
- **With `--lto thin` or `full`:** `_lto_ir()` adds the same flag to the
  pre-link `-flto` compiles. `llvm-lto2` then runs as without a profile
  (doc/bench_lto.md); its import and inlining decisions follow the profile
  through the summaries.

The profile from the plain instrumented build applies to all three modes.
LLVM instruments and annotates at the same point of the per-module and the
LTO pre-link pipelines, and the profile-use compiles report no hash
mismatches in any mode.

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
  (`pgo_sources_test_small()`).

Otherwise the small configuration compiles different code, whose profile
would not match.

Programs without a small input train on their measured input:

- SingleSource programs, which have no lit test unless `suite_settings`;
- programs whose small input is a different compile;
- programs whose small configuration runs them the same way.

The suite's own PGO mode (`TEST_SUITE_PROFILE_GENERATE`) trains on the
measured run line as well; bench.py does not use it.

External suites (doc/bench.md, "External suites") are refused for now.
Their training inputs come with them:

- SPEC trains on its `train` inputs and is measured on `test` by default
  or on `ref` for the full run.
- The compression suites train on a part of their corpus that the measured
  workloads leave out, and keep inputs training never saw.
- CPython trains on its own `-m test --pgo` set, vendored into its flake.

`pgo_train` in an external `.test` file's `BENCH:` lines is rejected until
then.

## Options

- `--pgo off` (the default), `--pgo train`, or `--pgo path:FILE.profdata`
  to compile with a given profile without training. It applies to every
  program and configuration of the run and composes with `--lto`.
- `--pgo-train-input {auto,small,same}` overrides every program's
  `pgo_train`.
- `--pgo-check-determinism` trains twice, fails the program if the
  profiles differ, and replaces the cached profile.

## Cache keys

The cache follows doc/bench.md, "Cache keys": one file per entry, no
locks, and the shared default state. `--state` is never needed.

- **`<h>.profdata`**, one per program and training input
  (`pgo_profile_key()`). The key holds:
  - the suite IR key's fields (suite, commit, flags, `-march`, CPU,
    clang's environment);
  - the instrumentation flags and the compilers;
  - every unit's source and flags;
  - the libraries;
  - the training input: `small` or `same`, the arguments, stdin, the
    runtime directory's name and the contents of its files, and the
    environment it runs in;
  - `setarch -R`;
  - `llvm-profdata`;
  - the harness code of `_pgo_train()`.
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

- the instrumented build fails;
- the training run fails its check, crashes or times out;
- it writes no profile, as with `abort()`, `_exit()` or a signal;
- `--pgo-check-determinism` finds different profiles.

## What llpc reads from the profile

llpc already consumes `!prof` branch weights (doc/branch_probability.md):
the metadata heuristic comes first in the chain, and the weights become
the blocks' successor probabilities at the transfer to MIR. The switch
lowering and the branch split take them too. What profile-guided IR adds
beyond that is dropped at the transfer for now:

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
2. **External suites:**
   - training builds from the compile commands;
   - `pgo_train` for their workloads;
   - SPEC's train/test/ref selection;
   - the held-out training corpus of the compression suites;
   - CPython's `--pgo` test set.
3. **Possibly:** context-sensitive profiles (`--pgo cs-train`), and named
   variants that put programs with and without a profile in one report, as
   doc/bench_lto.md plans for LTO modes.
