# Rust-specific choices

Decisions that belong to the Rust port rather than to the Python original.

## Build modes

| Command | Profile | Use |
| --- | --- | --- |
| `cargo build`, `cargo test` | `dev`, `opt-level = 1` | Everyday work, the test suite and the Python comparison script. Debug assertions and the verifier are on. |
| `cargo build --release` | `release` | Fast runs. The verifier is off by default. |
| `cargo build --profile profiling` | `release` plus line tables | Profiling with `sample` (macOS) or `perf`. |

Unoptimized code is about ten times slower than optimized (all 527 test inputs through `cg_test`:
113 s unoptimized, 11 s release, 11 s with `opt-level = 1`), so the dev profile optimizes lightly;
a full rebuild costs about 30 s.

## The verifier

`MIFunction::verify` checks the structure, types, def/use links and dominance of the MIR. The
driver runs it after every pass when `cfg!(debug_assertions)` holds, that is in dev builds and
under `cargo test`, and not in release builds. Before the fixes below it was the largest single cost; now it adds
about 7% (8.5 s against 8.0 s over the 527 test inputs). Set
`LLPARSE_VERIFY=1` or `LLPARSE_VERIFY=0` to force it either way. The input module of a run from
MIR text is always verified once.

The verifier avoids the usual costs of such checks: contexts for diagnostics are formatted only
when an error is reported (`ir::LazyStr`), the use-list check is linear in the number of uses,
and its sets use the integer-id hasher `ir::FastSet`/`ir::FastMap`.

## Per-pass timing

`LLPARSE_TIMING=1 cg_test FILE.ll` prints, to standard error, the time of each pass summed over the
functions it ran on (`ms`, the number of runs, the pass), slowest first, with the time of
verification, LLVM parsing and MIR printing as `(verify)`, `(parse LLVM)` and `(print MIR)`.

Release build, all 527 test inputs, in milliseconds (the verifier off):

| What | ms |
| --- | --- |
| `x86_strength_reduce` (LLVM level, loops only) | 3510 |
| printing MIR | 1890 |
| parsing LLVM | 520 |
| `legalize_x86_vectors` | 200 |
| `llvm2mir` | 140 |
| `lower_x86_mir` | 130 |
| all other MIR passes together | 190 |

The MIR passes take about 0.7 s of the roughly 6.3 s in total; the strength reduction on the LLVM
IR is the one pass that stands out. Printing and parsing only serve development.

## Profiling

    cargo build --profile profiling --bin cg_test
    target/profiling/cg_test test/x86/arith/wide_limbs.ll >/dev/null &
    sample $! 1 -mayDie -f /tmp/sample.txt

"Sort by top of stack" at the end of the report lists the hot functions. Left over after the
verifier fixes: constant printing (`llvm_print::constant_plan`, on the default hasher),
allocation, and about 40 ms of startup and parsing per run.

## Testing

Run `cargo test --no-fail-fast`: without it cargo stops at the first failing test binary and the
later ones do not run. `scripts/llvm2mir_compare.py` compares `cg_test` with the Python
implementation; see `doc/llvm2mir_port_plan.md`.
