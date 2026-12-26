# Rust-specific choices

Decisions that belong to the Rust port rather than to the Python original.

## Build modes

| Command | Profile | Use |
| --- | --- | --- |
| `cargo build`, `cargo test` | `dev`, `opt-level = 1` | Everyday work, the test suite and the Python comparison script. Debug assertions and the verifier are on. |
| `cargo build --release` | `release` | Fast runs. The verifier is off by default. |
| `cargo build --profile profiling` | `release` plus line tables | Profiling with `sample` (macOS) or `perf`. |

Unoptimized code is about ten times slower than optimized, so the dev profile optimizes lightly
(`opt-level = 1`).

## MIR arenas

Python's MIR objects belong to their function; Rust keeps them in arenas (`ir::Context`), one per
function: `mir::Module::contexts[i]` holds the blocks, operations and values of
`functions[i]`, numbered within the function. The contexts share the registry of opcodes, so an
opcode has one id in all of them. When the driver emits assembly it drops a function's context
once the function is written.

## The verifier

In debug builds and with `LLPARSE_VERIFY=1`, each MIR pass ends with at least a light check.
It checks block structure, terminators, successor probabilities, edge links and edge arity.
Ordinary instructions and use lists wait for full verification. Full checks run after
`llvm2mir` or MIR parsing, after instruction selection, immediately before and after scheduling,
after register allocation, after prologue and epilogue insertion and before emission after entry
alignment. Printing the final MIR of a sliced pipeline or reparsing also requires a full check.
Use `--verify-each` or `LLPARSE_VERIFY_EACH=1` to force a full check after every pass.

Use [`--check-regalloc`](regalloc_check.md) to check allocated value flow after register
allocation and after hoisting edge moves. This also checks ordered liveness and pressure.
`--verify-each` alone leaves the value-flow check off.

`PassRunContext` owns the cache for one function. A pass opts in with `managed_pass` and uses
`AnalysisManager` to query analyses and mark what survives. A full check independently replays
all surviving queries in a fresh cache. A stale result fails verification. The SSA check uses
the fresh dominator tree. Full checks also cover types, def/use links, dependency cycles before
scheduling, definition order after scheduling and register lifetimes. A failure identifies the
stages since the previous full check.

Release builds run the full verifier after register allocation. Set `LLPARSE_VERIFY=2` to check
again before emission, including final register classes, or `LLPARSE_VERIFY=0` to skip pass checks.
This skips the preselection walk too, while the legalizers and selection still enforce phase order.
Standalone MIR input always receives a full check. LLVM input is verified on parsing and, when
checking every pass, between the steps of strength reduction.

Full checks also verify the generic MIR phase. Transfer starts the history.
Aggregate splitting, vector legalization, wide integer lowering and scalar
legalization each advance it even if they make no changes. Each step can
repeat. The verifier checks all guarantees reached so far in one walk,
using the legalizers’ predicates. It checks lane-wise results against the
widest available vector registers and leaves existing ABI carriers alone.

Immediately before selection, both debug and release builds check the
accumulated guarantees unless a full check just covered that input.
Selection requires the scalar carrier phase and creates a function without
a phase. MIR text omits this history. Reparse preserves it, and a capture
resumed with `--start-before` or `--start-after` recovers the last milestone
before the first requested stage, stopping at selection. Standalone MIR
passes leave unknown history alone.

The verifier is cheap enough to stay on in dev builds: contexts for diagnostics are formatted only
when an error is reported (`ir::LazyStr`), tables go by the numbers of values, operands and edges,
and the checks of register lifetimes run only where a quick question
cannot say that the block is right (`mir/verify_quick.rs`). The questions report nothing, so
messages do not depend on them; `tests/compiler/verify_quick.rs` compares the two on damaged MIR.

Before scheduling, the verifier checks for dependency cycles once all other checks pass.
It walks from operations to their operands’ definitions across the whole function, using an
explicit stack. Block arguments stop the walk, so a loop may carry values over back edges.
After scheduling, dominance and definition order cover this check.

## Per-pass timing

`LLPARSE_TIMING=1 cg_test FILE.ll` prints, to standard error, the time of each pass summed over the
functions it ran on (`ms`, the number of runs, the pass), slowest first, with the time of
verification, LLVM parsing and MIR printing as `(verify)`, `(parse LLVM)` and `(print MIR)`.
The emission timer covers writing each function, with module output in `(emit module data)`.
The `(stack coloring)` detail is included in `x86.frame.x86_layout_frame`. Subtract it from
frame layout if listing both in an additive breakdown.

Printing MIR and parsing LLVM only serve development; they are not part of what a pass costs.

A build with `--features heap_stats` also prints what each pass allocates
([mir_layout.md](mir_layout.md), Measuring).

## Profiling

    cargo build --profile profiling --bin cg_test
    target/profiling/cg_test python/test/x86/arith/wide_limbs.ll >/dev/null &
    sample $! 1 -mayDie -f /tmp/sample.txt

"Sort by top of stack" at the end of the report lists the hot functions.

## Testing

Run `cargo test --no-fail-fast`: without it cargo stops at the first failing test binary and the
later ones do not run. `scripts/llvm2mir_compare.py` compares `cg_test` with the Python
implementation, stage by stage or as assembly; `AGENTS.md` (Checks after a pin move) and
`doc/x86_passes.md` say how.

## Test layout and build times

`tests/` holds eight merged test crates (`tests/compiler/`, `tests/llvm1/` ... `tests/llvm7/`; one
module per test file; `scripts/merge_tests.py` made them) and the nine files
(`tests/llvm_iv_users.rs`, `tests/llvm_lsr_*.rs`) that include `examples/support/*.rs`, which
address the crate root (`crate::...`) and so stay crates of their own. Tests are still selected one
by one: `cargo test --test llvm3 llvm_linked_loop_simplify::` runs one module,
`cargo test --test compiler x86_select` another group. A new test file goes in the module list of
the crate it belongs to (`tests/GROUP/main.rs`).

Few test executables keep the link time down: linking and starting a binary costs more than
the tests in it.

Debug info: the `dev` profile (used by `cargo test`) keeps line tables only (`debug =
"line-tables-only"`), enough for backtraces and `sample`. For a debugger use
`cargo test --profile debug-full` (or `CARGO_PROFILE_DEV_DEBUG=2 cargo test` for once).

Linker: Apple's `ld64` through the Nix clang wrapper. A different linker would be a
`[target.'cfg(...)'] rustflags` entry in `.cargo/config.toml`.
