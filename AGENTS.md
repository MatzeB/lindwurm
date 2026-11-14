# AGENTS.md — llparse

LLVM IR parser and experimental x86-64 backend. The backend is being rebuilt
in phases: LLVM transfers to generic MIR, which is legalized and rewritten
to x86 MIR before scheduling, register allocation, and assembly emission.

## Quick start

```bash
bash scripts/test.sh        # pytest: .t, .mi and Python tests in test/
bash scripts/lint.sh        # ruff format + ruff check + ty check
```

After a series of code changes, always run linting and tests before considering
the task complete.

**Python 3.12+ required**; `.venv/` (the dev env with tools + deps) is 3.14.

## Module overview

| Package | Purpose |
|---|---|
| `ir/` | Generic MLIR-inspired IR: `Value`, `ValueProducer`, `Operation`, `Block`, `Region`, `OperationName`, `Trait`, plus `mutate.py`, `critical_edges.py`, `verify.py` and `print.py` |
| `ir_transform/` | Passes over that IR: code placement, with function-wide CSE and target policies (`cse.py`) |
| `graph/` | CFG utilities (postorder traversal, dominator tree, loops) |
| `llvm_ir/` | LLVM-level data model: module, function, basic blocks, instructions, types, constants (`float_format.py` holds the bit-exact floating point encodings), globals, comdats, attribute groups, metadata, linkage; `intrinsics.py` gives an intrinsic declared without attributes those LLVM assigns it by its name |
| `llvm_parse/` | `.ll` frontend: `scanner.py` → `tokens.py` → `parser.py` |
| `llvm_print/` | Prints `llvm_ir` back out as `.ll` |
| `llvm_analysis/` | Analyses of LLVM IR: `recurrence.py` describes loop values as add recurrences for strength reduction, `branch_probability.py` LLVM's static branch probabilities |
| `llvm_transform/` | Transformations of LLVM IR before transfer: loop strength reduction (`strength_reduction.py`, with `lsr_formula.py`'s formulas, costs and target policy interface and `lsr_expand.py`'s expander), LoopSimplify form and LCSSA (`loop_simplify.py`), and the fixed counter rewrites used without a policy (`induction.py`); the x86 policy is `x86/strength_reduction.py` |
| `mir/` | Machine IR built on `ir/`: `MIModule` (a compilation unit), `MIFunction`, `MIOperation`, stack and state modeling, register descriptions with the registers assigned to values and liveness stepped across an operation (`registers.py`), symbol references (`symbol.py`), `verify.py`, the CFG analyses `--print-analysis` prints (`cfg_analyses.py`), the order dumps of unscheduled MIR show and order-sensitive passes take (`definition_order.py`) |
| `mir_parse/` | MIR text frontend (doc/mir_syntax.md): `scan.py` → `parse.py`, whose `ParseContext` hooks let a target read its operations, registers and properties (`x86/parse.py`) |
| `mir_print/` | Prints MIR (`print.py`): the module's data, functions and their operand constraints, through `ir/print.py`'s walk |
| `isel/` | LLVM-to-MIR transfer, target-independent instruction selection and legalization, shared known-bit, demanded-bit, unsigned-bound and carried-value queries (`generic_analysis/`), LLVM-style operations and shared typed properties (`generic_ops.py`), target-independent extension operations (`generic_ext_ops.py`) and field verification (`generic_verify.py`), ordered operation/callee rewrite rules and their runners (`rewrite.py`), their statistics, limits and contract check (`rewrite_debug.py`), the builders those rules use (`rewrite_utils.py`), calling-convention model (`calling_convention.py`) |
| `scheduler/` | Target-independent scheduling, edge moves, tail duplication and block layout |
| `regalloc/` | Target-independent register allocation, liveness and edge reconciliation; `regalloc.py` owns `CommutationInfo`; `analyses.py` prints the allocator's analyses for `--print-analysis` |
| `passes/` | Pass execution with printing, before/after hooks, and stop points |
| `x86/` | x86-64 backend: isel, combine, regalloc, `calling_convention.py`, `operands.py` (operand kinds, adding operands), `frame.py` (stack layout), `callee_saves.py` (pushing spilled callee-saved registers), emission |

## Documentation

`doc/` explains the design of the backend passes — what they do, why they are
shaped the way they are, and what is left:

| Document | Covers |
|---|---|
| `doc/isel.md` | LLVM-to-MIR transfer, state chain, block arguments, and the earlier generic selector design |
| `doc/switch_lowering.md` | Switch lowering plans, LLVM research, and remaining backend integration |
| `doc/passes.md` | Pass execution, hooks, printing, and stop-boundary ordering |
| `doc/mir_tests.md` | Standalone MIR captures, unified pass driver, literal output tests and updates |
| `doc/mir_syntax.md` | Complete MIR text grammar, dialect imports, and operation spellings |
| `doc/mir_self_contained.md` | MIR after `llvm2mir`: compilation-unit data, function and operation properties, symbol references, captures and enforcement |
| `doc/mir_verify.md` | MIR register constraints, lifetimes, and final SSA verification |
| `doc/arbitrary_and_undef.md` | Undef, poison and freeze in generic MIR (LLVM's rules, the rewrites that freeze), `ARBITRARY` as `freeze(undef)` in target MIR after selection: uncommitted and committed instances, selection to immediates, what is left |
| `doc/stack_coloring.md` | Stack-object coverage guarantees, contents SSA reconstruction, and interference-based coloring |
| `doc/x86_stack_coloring.md` | Stack access modeling, frame offset sharing, callee-save exclusions, and coloring switches |
| `doc/regalloc_check.md` | Checking that register allocation preserved value flow (`--check-regalloc`) |
| `doc/regalloc_ideas.md` | Proposals for the allocator's spill choices, with root-cause evidence, the default-off experiments (`--regalloc-experiment`), and the regression ledger a change needs |
| `doc/x86_isel.md` | x86 instruction selection: operand forms, addresses, arithmetic, comparisons, flag reuse, calls, thread-local variables per TLS model |
| `doc/x86_vectors.md` | Fixed SSE2 vectors, wide memory legalization, benchmark priorities, and the remaining vector work |
| `doc/vector_legalization.md` | Vector legalization by type and operation actions after LLVM's LegalizeTypes: the design, the unrolling decision, the steps that replaced the per-graph scalar fallback, what is left |
| `doc/x86_emit.md` | x86 assembly emission: ELF and Mach-O from the target triple, the format descriptor, global data (layout, relocations, sections, linkage), cross-target `llpc` |
| `doc/x86_unwind.md` | Unwind information: which functions get tables, keeping callee-saved values recoverable on paths without a return, CFI rows from the final code, the LSDA, Mach-O, and the plan |
| `doc/infinite_loops.md` | Infinite loops: a never-taken way out (`ALWAYS`, x86 `LOOP_INFINITE`), how other compilers model endless loops, the pitfalls and how ours meets them |
| `doc/x86_cmov_conversion.md` | Turning cmov groups of innermost loops into branches: the critical path model, profitability, the rewrite, LLVM differences |
| `doc/x86_macro_fusion.md` | CPU-tuned adjacent flag/branch scheduling, pressure limits, and preserving pairs through select lowering and edge moves |
| `doc/x86_flags.md` | x86 condition codes: negation versus inversion, the floating-point conditions after `ucomis` and those that need two tests |
| `doc/induction.md` | The fixed loop counter rewrites that strength reduction replaced for x86: rotating updates, counting down to the exit |
| `doc/strength_reduction.md` | LLVM's loop strength reduction and our port of it: analysis, uses, formulas, the x86 policy, checking decisions against LLVM, what is left |
| `doc/placement.md` | Code placement: hoisting, sinking, what is pinned |
| `doc/branch_probability.md` | Static branch probabilities: LLVM's BranchProbabilityInfo ported, stored on MIR blocks, consumers, what is left, timing risks |
| `doc/demand_placement.md` | Shared demand placement: convex hulls, SCCs, budgets, and frequency costs |
| `doc/x86_placement.md` | x86 property copying for demand placement |
| `doc/ssa_construction.md` | Lazy SSA construction: variable maps, sealing predecessors, edge inputs, and trivial argument removal |
| `doc/cse.md` | Function-wide CSE and target policies |
| `doc/load_store_combining.md` | Combining narrow loads and stores: what exists, what LLVM combines, the variants ranked by measured frequency, halves of words computed apart, half tests in x86 selection, runs of constant stores, field copies as vectors, floating-point constants selected and stored as integer bits, and where poison keeps generic MIR from a wide access |
| `doc/memory_disambiguation.md` | Whether two accesses can share a byte and whether a load's bytes stay unchanged along the state graph: affine addresses, distinct objects, the bounded walk, and the plan for folds, calls, TBAA and scopes |
| `doc/generic_simplify.md` | Instruction simplification of generic MIR after combinespec's rules, and checking it against their examples |
| `doc/scheduling.md` | Instruction order within blocks: libfirm's normal scheduler, loop-carried values |
| `doc/x86_cse.md` | The x86 policy: `cmp` sharing the flags of `sub`, recomputing flags |
| `doc/block_layout.md` | Block order for emission: libfirm's greedy scheduler, loop rotation |
| `doc/tail_duplication.md` | Copying small return blocks into the predecessors that jump to them, before and after register allocation |
| `doc/false_dependencies.md` | Zeroing registers an instruction only partly writes, after LLVM's BreakFalseDeps |
| `doc/bench.md` | Benchmark cache layout, process/thread profiles and measurement workflow |
| `doc/bench_lto.md` | Benchmarking under LTO: the proven ThinLTO/full LTO recipes that stop before code generation, symbol resolution, `--lto` in bench.py, cache keys, the staged plan |
| `doc/bench_pgo.md` | Benchmarking with profile-guided IR: clang-trained IR instrumentation, training inputs (`SMALL_PROBLEM_SIZE` or the measured one, flagged), `--pgo` in bench.py, cache keys, reports, what llpc reads from profiles, what is left |
| `doc/benchmark_log.md` | Dated measurements of changes, newest first, with the benchmark setup |
| `doc/llvm_comparison.md` | Why llpc sometimes beats llc, grouped by cause: verified code differences, timing limits and regression-guard proposals |
| `doc/test_performance.md` | What the test suite spends its time on, what made it faster, measurements and what is left |

A module's docstring states its interface and requirements; the document
behind it holds the algorithm, the reasoning and the ideas. Generic documents
stay target-neutral; what a target adds goes into `doc/<target>_<topic>.md`.
Keep both in step with the code. Design documents carry no benchmark
results: those date quickly and go into `doc/benchmark_log.md`, with the
commit they measure. Other notes: `analysis/README.md`,
`asm2mir/README.md`, `x86/llvmtables/README`, and `TODO.md` for open work.

## Compilation pipeline

The active `cg_test.py` path starts with `parse` → `x86_strength_reduce` (LLVM IR) → `llvm2mir` →
[`x86_rewrite_libcalls` → `duplicate_returns_for_tail_calls` →
`x86_rewrite_memory_calls`] → `legalize_x86_vectors` →
[`remove_unread_loads` → `cse_constants`] → `lower_x86_switches` → [`lower_x86_mir` →
`lower_wide_integers` → `lower_x86_selects` → `split_x86_conditions`] →
[`plan_x86_abi` → `legalize_scalar_types` → `materialize_x86_abi` → `legalize_scalar_operations` → `sink_guarded_loads`], then:

`x86_select_instructions` (generic MIR to x86 MIR) → `x86_combine` →
`split_critical_edges` → `x86_duplicate_return_blocks` → `place_operations` →
`x86_convert_cmovs` →
`schedule_function` → `widen_setcc` →
`x86_allocate_registers` → `x86_reconstruct_stack_contents` →
`hoist_edge_moves` → [`x86_layout_frame` → `x86_prologue_epilogue`] → [`x86_duplicate_indirect_branches` → `x86_late_combine` →
`x86_duplicate_return_blocks` → `x86_insert_vzeroupper` → `layout_blocks` → `x86_duplicate_jump_targets` →
`x86_break_false_dependencies` → `x86_use_evex_forms`] → `x86_emit_function`

`llvm2mir` separates ordinary, builtin and inline-assembly calls (including
explicit builtin/assembly branch-call kinds), and normalizes infinite loops
before returning; there is no separate normalization stage. The two stages
in `x86/isel/call_rewrites.py` use `isel/rewrite.py:rewrite_calls` with
separate registries: scalar libcalls then memcmp, followed by tail-return duplication,
then memory intrinsics and masked accesses. Return duplication sees the cold
sqrt calls and tail memory calls before expansion. Unread-load removal remains
separate. `isel/rewrite.py` supplies ordered operation/callee rules
and their runners, `apply_rewrites()` with optional whole-function fixpoint
scans among them; `lower_x86_mir` runs `rewrite_generic_mir` with
`x86_rewrites(policy)`, x86's lowering rules and the generic `R_*` rules
in one registry (`rewrites_of()`), and the rule bodies build with
`isel/rewrite_utils.py`. After whole-word memory and slice combining,
`lower_x86_mir` runs the target's free-width demotion and its cast/comparison
cleanup in a final fixpoint before instruction selection.
See `cg_test.py:cg_function()`
for the active usage.
Each MIR pass result is checked by `check_function()` from `mir/verify.py`;
the passes in brackets are merged passes, whose result is checked once, after the last of them
(doc/passes.md). Coverage is transitional;
some backend tests remain failing while generic MIR legalization is completed.

The surrounding passes and callee-save value model make allocation tractable:

- **Critical edge splitting** gives each critical edge its own block. A
  terminator with two targets otherwise has to set up both targets' block
  arguments before branching, and those copies collide. It runs before placement, so a value
  used on one edge only can sink into that edge's block. The algorithm is in
  `ir/critical_edges.py`; `mir/critical_edges.py` supplies block naming, and
  callers add jump instructions to the returned blocks.
  `split_edge()` is usable on a single edge. After allocation, conflicting
  transfers on noncritical edges also get a private block: even a destination
  with one predecessor can need registers its sibling still reads.
- **Code placement** decides the block of every operation that is free to
  move: up to the deepest definition among its operands, CSE over the whole
  function, then down to the cheapest block above all uses. Optional bounded
  demand placement (disabled by default) may make copies on alternative paths
  when that reduces execution frequency, with the single-definition result as
  fallback. Instruction selection therefore need not care where it puts a
  constant. Whatever threads state is pinned. A target can pass a `CSEPolicy`
  that says which different instructions compute the same. An earlier generic
  constant CSE pass shares scalar constants and globals before switch lowering.
- **Cmov conversion** (`x86/cmov_conversion.py`, LLVM's X86CmovConversion)
  turns CMOV groups of innermost loops into branches where that shortens the
  loop's critical path by enough to pay for some mispredictions. It runs
  after placement, whose CSE gives the CMOVs of one comparison one flags
  value, and keeps critical edges split.
- **Scheduling** orders each block for low register pressure with libfirm's
  Sethi-Ullman based normal scheduler, reads the old value of a loop-carried
  block argument before computing the next one, and repairs flag lifetimes;
  the pressure scheduler (`scheduler/pressure.py`) then reorders that result
  by tracked liveness per register bank.
- **Callee-saved registers** arrive as fixed-register entry arguments and feed
  fixed-register operands on every return. They are ordinary SSA values: the
  allocator spills them under pressure, carries their stack slots across
  blocks, and reloads them into their original registers at the return.
  A spill slot that only ever holds such a value becomes a push in the
  prologue and pops in the epilogues (`x86/callee_saves.py`).
- **Edge moves** (`scheduler/edge_moves.py`) that register allocation left in
  a split edge block move in front of the predecessor's branch where that is
  free to do, so that block layout can forward the emptied block.
- **Frame layout** assigns rsp-relative offsets to the stack objects that
  spilling created, decides which callee-saved registers the prologue pushes
  (their slots go at the top of the frame), and the `sub rsp` for the rest.
  Private spill slots and proven direct-access locals with noninterfering
  contents share offsets by default;
  `--no-stack-coloring` disables sharing in `cg_test.py` and `llpc`.
  The most frequently accessed bytes go nearest the addressing register,
  for one-byte displacements.
- **Prologue/epilogue lowering** replaces `FrameSetup` with the pushes and a
  `sub rsp`, and inserts the `add rsp` and pops before returns and tail calls,
  removing the spills and reloads they replace. With a frame pointer, RBP is
  pushed first and set from RSP before other saves; the final epilogue pop
  restores it. Dynamic-stack teardown finds the pushes from RBP. Their RSP,
  EFLAGS, and state values participate in normal MIR verification and costing.
- **Tail duplication** (`scheduler/tail_duplication.py`, LLVM's
  TailDuplicator) copies small blocks that return into the predecessors
  that jump to them: right after critical edge splitting the joins of
  values, so each path returns its own values without join copies, and
  again after the epilogue is in place, any return of at most two
  instructions. After block layout, a jump to a block of two instructions
  that jumps on, where layout left the jump taken, takes a copy of it.
- **Block layout** (`scheduler/block_layout.py`, libfirm's greedy algorithm)
  runs after frame layout as an in-place pass. It reorders the function blocks,
  rewrites forwarding edges and their arguments, removes unreachable and safe
  jump-only blocks, and sets `BLOCKS_LAYOUTED`. The emitter consumes that order
  and inverts a conditional branch whose taken target comes next. Cost estimates
  discount fallthroughs only once the property is set. Layout also aligns hot
  loop blocks that are mostly entered by a jump, as LLVM does, through
  `MIBlockProperties` in `Block.properties`; the MIR prints it as `align=16`.
- **False dependencies** (`scheduler/false_dependencies.py`, LLVM's
  BreakFalseDeps) run last but one: an instruction writing only part of its
  register, such as `cvtsi2sd`, gets a zeroing `xorps` in front where the
  register was written less than 64 instructions before on some path.
- **EVEX registers** (`x86/evex.py`): on AVX-512 targets the operands of
  instructions with an EVEX form may take xmm16 to xmm31 in allocation, and
  the instructions given one of those take their EVEX opcodes last.

Entry points, all usable directly on `.ll` files:

| Script | Purpose |
|---|---|
| `cg_test.py` | LLVM/MIR pass driver and assembly emission; `--run-pass`, `--start-*`, `--stop-*`, and standalone captures (doc/mir_tests.md) |
| `simplify_test.py` | Print simplified generic MIR; `--combinespec` checks the rules against combinespec's examples |
| `scripts/bench.py` | Build, check and time llvm-test-suite programs or `.ll` files with our backend and `llc -O3`, or two checkouts against each other, and C/C++ programs with the flake's GCC 15.3.0 too (`-c gcc`); pinned `perf stat`, averaged over code offsets; clang, clang++ and llc from the root flake's pinned LLVM 23.1.0 (`--toolchain llvm21`, `path` or `path:DIR` for others), DynamoRIO, from the same flake, the default instruction profiler (`--profiler callgrind` or `bolt` selects alternatives); `--instruction-db` records the selected profiler's per-instruction counts in DuckDB (`uv run --group bench`) (`--help`) |
| `scripts/bench_diff.py` | Compare executed or static instruction classes per function between benchmark configurations or IR compiled with two checkouts, with gaps to llc (doc/bench.md) |
| `scripts/lsr_compare.py` | Compare our strength reduction decisions with those of an `opt` built with assertions (`LSR_OPT=...`), loop by loop |

## Tests

New tests and runtime checkers are LLVM IR (`.ll`), never C. Give a runtime
checker a `main`, report named failures through a `check` helper and `puts`,
and return the number of failures. Compile both the tested module and the
checker with `cg_test.py`, then link their assembly with `cc -w`. See
`test/x86/emit/global_data_check.ll` for the style.

SSA values use `%name` (unnamed definitions are `%0`, `%1`, ...), physical
register operands use `$x.rdi`, register constraints in types use `x.rdi`, and
named constants use dialect namespaces such as `$g.slt` and `$x.sign`. Register
classes use lowercase dialect-qualified names such as `x.gr64`; subregister
indices are type parameters, as in `x.gr64<sub_32bit>`.

Standalone MIR files use `func @name` and require file-level `target triple`
and `target datalayout` declarations, and use the `.mi` extension. `.mir` is
reserved for LLVM MIR and `cg_test.py` rejects it with a rename hint. See
`doc/mir_tests.md` for captures and literal output
updates; `doc/mir_syntax.md` is the reference for the full text grammar.

MIR blocks start with `^label(...):` and continue until the next label or the
function's closing brace; operations are indented two spaces under the label.
Use `//` for MIR comments and `// RUN:` headers. Address operand references
such as `#0` remain valid.

Tests are [prysk](https://www.prysk.net/) `.t` files below `test/`, paired with
the `.ll` inputs in the same directory. A `.t` file puts the repo root on `PATH`
(`${TESTDIR}/../..` or `${TESTDIR}/../../..`, by depth) and runs one of the
entry-point scripts, comparing stdout literally — so expected output is
regenerated by running the command, not hand-edited. A failing test leaves its
actual output next to it as `foo.t.err`; after an intended change, move it over
`foo.t` and read `git diff` to check that only the expected lines moved.
`prysk --shell="$(command -v bash)" -i -y test/x86/isel/foo.t` does the same
in place.

A test of the emitted assembly is a `.mi` file too, captured right after
`llvm2mir` and run to emission (`*_asm.mi`; doc/mir_tests.md). A single-pass
MIR test is a `.mi` file alone: a `// RUN:` line with driver
options, the input functions, and after each function a `// ```output` block
of comment lines holding what it prints. pytest, and with it
`scripts/test.sh`, collects every `.mi` with a RUN line (`conftest.py`), so
such a test needs no `.t` wrapper; `.mi` files without one are inputs of other
tests.
`cg_test.py --update FILE.mi` or `pytest --update-mi FILE.mi` rewrites the
blocks; a failed check leaves `FILE.mi.err`, the file an update would write.
See `doc/mir_tests.md`.

`test/` is organized by topic; file names keep their prefix (`cg.`, `parser.`,
...), so a name alone still finds a test:

| Directory | Contents |
|---|---|
| `test/llvm_parse/` | `.ll` scanner, parser and printer: `parser.*`, `scanner.*`, print roundtrip, use lists, annotations, data layouts |
| `test/asm2mir/` | Importing LLVM's assembly, and the inputs only its corpus uses |
| `test/simplify/` | `simplify_test.py` on generic MIR |
| `test/mir/` | MIR printing, parsing, `cg_test.py --run-pass`, verification of hand-written MIR, the MIR dump roundtrip of every `.ll` |
| `test/inputs/` | Programs that tests of several areas, docs or tools share (`euclid`, `queens`, `abs`, `minimal`, ...) |
| `test/x86/isel/` | Single-pass `.mi` tests of instruction selection, by operation |
| `test/x86/schedule/` | Single-pass `.mi` tests of the scheduler |
| `test/x86/address/` | Addressing modes, `lea`, GEP offsets |
| `test/x86/arith/` | Arithmetic, division, extensions, demanded bits, conversions, intrinsics |
| `test/x86/memory/` | Read-modify-write, store merging, masked memory, narrow memory operations |
| `test/x86/conditions/` | Single-pass `.mi` for flags, conditions, selects, cmov conversion and switches; `*_asm.mi` for emitted assembly; `.t` for CLI integration |
| `test/x86/loops/` | Single-pass `.mi` placement/hoisting; `*_asm.mi` for LLVM strength reduction and scheduler/allocation interactions in the assembly |
| `test/x86/calls/` | Single-pass `.mi` call lowering, ABI, selection and invoke allocation; `*_asm.mi` for emitted calls, tail jumps and exception tables; `.t` for running unwinding |
| `test/x86/regalloc/` | Single-pass allocation, spilling and rematerialization; assembly integration |
| `test/x86/regalloc_loops/` | Single-pass loop allocation; assembly guards for cold frames and saved-register restoration |
| `test/x86/frame_layout/` | Single-pass frame/edge/epilogue/dependency tests; assembly integration and CLI guards |
| `test/x86/vector/` | Single-pass `.mi` SSE/AVX legalization, selection, spills and `vzeroupper`; `.t` feature diagnostics and approved guarded division oracle |
| `test/x86/emit/` | Assembly directives/relocations, pools, global data and whole programs as `*_asm.mi`; driver options as `.t`; TLS pass captures |

A `.t` keeps its inputs, `_check.ll` runtime checkers and `_sse4`/`_avx`
variants in its own directory. New tests and runtime checkers are LLVM IR
modules, never C: a checker is an `.ll` module with a `main` (see
`test/global_data_check.ll`: loads, `icmp`, a `@check` helper that `puts` the
failed check's name, exit status = number of failures), compiled by
`cg_test.py` like the module under test. An input that tests of different
areas read goes to `test/inputs/`, and one shared within `test/x86/` goes
with the majority, referenced as `${TESTDIR}/../isel/foo.ll`. Tests that
cover every LLVM module (`test/unit/test_print_roundtrip.py`, `llvm_uses.t`,
`test_mir_roundtrip.py`, `test/unit/test_llvm2mir.py`) search all of `test/`
except `test/unit/`, so a new input anywhere is picked up. Python unit tests stay in `test/unit/` and
`ir/tests/`, and name inputs relative to `test/`. The target-neutral allocator
reconciliation cases and their shared stub helpers live in
`test/unit/test_reconcile.py`.

Every test has 300 seconds (`timeout` in `pyproject.toml`, from
pytest-timeout), so a hang fails rather than holding up its worker and the
run. For the same reason the IR classes of `ir/` and `llvm_ir/` keep their
`repr` short: pytest takes the repr of whatever a failing test had in reach,
and a generated dataclass repr that follows operands to their uses and back
does not come to an end. A new field that links back or sideways needs
`field(repr=False)`; `test/unit/test_repr.py` checks.

`scripts/test.sh` sets `PRYSK_SHELL="$(command -v bash)"`: the `.t` files are
bash, and pytest-prysk would run them with `/bin/sh`, dash on Debian. Test
paths among its arguments replace the default `test/ ir/tests/`, so `bash
scripts/test.sh test/x86/conditions/cg.cmov_conversion.t
test/x86/isel/pass_abs.mi` runs just those two; other arguments, such as `-k`
or `--update-mi`, go to pytest as well. The full run, without arguments,
passes `--require-prysk` and fails if no `.t` test ran.

Two traps of the environment, handled in the repository: pytest-prysk skips
every `.t` file whose absolute path has a hidden directory, a checkout below
`~/.local` for instance, so `conftest.py` collects those whose path inside
the repository is not hidden; and `test/` is a regular package
(`test/__init__.py`), since a namespace package loses to the standard
library's `test` package that Nix's Python installs, and `test.mir.fixtures`
would not import. The `.t` files need bash, `cc` and grep (`grep -qw flag
/proc/cpuinfo` for CPU features), not `rg`.

## Code style

- Avoid inner functions unless a closure is essential. Prefer module-level
  helpers with explicit state arguments or methods on a context object,
  especially in hot paths: nested definitions create a function on each outer
  call, and captured state adds closure access overhead in CPython. Measure
  performance-sensitive changes rather than assuming a speedup.
- Add `from __future__ import annotations` at the top of every source file
- Use `@dataclass(slots=True)` for all dataclasses
- Type hints required for all function signatures (`ty check` enforces this)
- Do not define `__all__` — we never use `from x import *`
- Suppress typechecker diagnostics with `# ty: ignore[rule-name]`, using the
  rule name ty prints. A bare `# type: ignore` also works, but the mypy-style
  `# type: ignore[attr-defined]` silently does nothing — ty only recognises its
  own rule names inside the brackets.

## Non-obvious conventions

- **Op identity**: `OperationName`, `Value` and `Block` use
  `object.__eq__`/`__hash__` — always compare with `is`, never `==`
  (`test/unit/test_identity.py` checks subclasses).
- **Identity keys**: use objects directly as dict/set keys when their classes
  have identity equality and hashing. For unhashable or value-equal objects,
  `identity_key(obj)` from `llvm_ir/identity.py` gives a strong, hashable wrapper that
  compares with `is`; it also works inside tuple keys. A raw `id(obj)` does not
  retain the object, so its address can be reused while a stale key survives.
  `scripts/lint.sh` runs `scripts/check_identity.py` to reject raw `id` calls,
  callback references and builtin imports/accesses. A reviewed exception needs
  `# id-ok: reason` on the use's line or the preceding comment line; explain
  what retains the objects or why the address is only diagnostic output.
- **SSA definitions**: block arguments and operation results are `Value`s with
  `owner: ValueProducer` and `number: int`. `Block` and `Operation` are producers;
  blocks use the reserved `BLOCK` opcode. Dispatch on `value.owner.name`, or
  check the owner's class when accessing block- or operation-specific fields.
  `value_block(value)` gives the defining block, or `INVALID_BLOCK` for a
  detached operation.
- **Operand lists**: `Operation.operands` contains instruction inputs as
  `OpOperand`s. `Block.ins` and `Block.outs` contain `BlockEdge`s, whose
  `BlockEdgeOperand`s feed the destination's block arguments. Edge uses occur
  after the source terminator's results are defined. `ControlFlowShape` on an
  opcode describes its ordered outgoing edges; branch targets are implicit.
  A `NORETURN` terminator (x86 `TRAP`, selected for `unreachable`) has no edge
  at all, so not every block reaches the exit block: anything walking the CFG
  backwards has to start from every block without successors, as
  `compute_liveness()` does.
- **IR mutation**: use helpers in `ir/mutate.py` (e.g. `replace_uses_with`) or
  `Operand.set()`/`clear()` rather than modifying `value` and use lists
  directly. `Operand.value` and `Operation.block` are non-optional fields:
  unresolved or cleared operands use `INVALID_VALUE`, and detached operations
  use `INVALID_BLOCK`. Compare these sentinels by identity; they are not valid
  IR definitions, and `INVALID_VALUE` never collects uses.
- **Typed properties**: `Operation.properties` is `object`, so narrow it
  before reading fields. GEP uses `GetElementPtrProperties` with the LLVM source
  element type and wrap promises. Allocations use `AllocaProperties` with a required
  LLVM allocated type. Loads/stores use `LoadProperties`/`StoreProperties`,
  sharing `MemoryAccessProperties` and LLVM's `AtomicOrdering`. Gathers use
  `GatherProperties`; compare/exchange and RMW use typed subclasses of
  `AtomicAccessProperties`, while fences use `FenceProperties`. Atomic
  orderings and RMW names reuse the LLVM model. Comparisons use `CompareProperties` with the existing
  LLVM `Predicate` enum. Branch hints use `BranchProperties`, aggregate/limb
  paths use `IndicesProperties`, and the funclet marker `catch_switch`
  uses `CatchSwitchProperties`.
  Selects use `SelectProperties` for fast-math flags and branch hints;
  floating negation uses `FNegProperties`. Both reuse LLVM's flag table.
  Generic binops use `BinOpProperties`, casts use
  `CastProperties`, and calls use their
  corresponding `CallProperties` classes in `isel/generic_ops.py`.
  Operations fully described by operands, result types and edges use plain
  `MIOperationProperties`; they reject semantic attributes and retain no origin
  chain. Debug records use `DbgRecordProperties`; all generic opcodes have
  declared schemas, with no dynamic property dictionaries or origin chains.
  `op.props(PropertiesType)` checks `isinstance` and
  returns the existing properties with the requested static type. Use it
  instead of repeating a property read and a narrowing assertion. When opcode
  or trait dispatch establishes a shared field contract across generated
  property classes, cast to the narrow protocol in `x86/operands.py` or
  `mir/mioperation.py`; do not cast to `Any`.
- **Clobbers and calls are two traits**: `MI_CLOBBERS` says an operation
  overwrites the registers of its properties' `clobbers` mask, which
  `clobbered_register_units()` reads; allocation, scheduling, placement and
  the verifiers care about that. `IS_CALL` says it calls other code: an
  aligned frame (`has_calls()`), a return address below RSP, `vzeroupper`,
  call sites for unwinding, tail duplication. Calls have both; inline
  assembly only clobbers. Test whichever property the code depends on.
- **Operands carry constraints**: every MIR instruction operand has an entry in
  `operand_constraints()`. Add and remove them with `add_mi_operand()` /
  `remove_mi_operands()`, never with the raw `ir/` equivalents, or the two
  lists drift apart. Generic passes in `ir/` therefore take an
  `OperandsRemapped` hook when they reshuffle operands; `remap_mi_operands()`
  is the MIR one. Edge operands take their constraints from destination block
  arguments and do not need this hook.
- **Operand indices stored elsewhere**: `MIOperandSpec.operand_index` sits on
  the `MIOperationName` shared by every instance of an opcode, so an operand at
  such a position can never move — `remap_mi_operands()` asserts this rather
  than trying to fix it. Indices held *per operation* can move: a properties
  value that implements `ReferencesOperands` (x86's `AddressProperties`, whose
  `base`/`index` name operands) gets remapped automatically.
- **`ir/` is shared with the pycompile project**: a file there is meant to be
  either byte-identical in both or absent from one; `critical_edges.py` exists
  only here. Keep changes portable, and copy them across rather than letting a
  file drift. **Currently out of sync**: the explicit block-edge model
  (`BlockEdge`/`BlockEdgeOperand` replacing `BlockOperand`) changed `ir.py`,
  `mutate.py`, `verify.py` and `print.py` here, and pycompile still has the
  old model. Porting it means adapting pycompile's users of the old API, not
  just copying files; until that happens, do not copy these four files across
  in either direction. `Block.properties` and the `print_block_attributes`
  hook of `ir/print.py` are also new here and belong in the same port.
  `ssa_construction.py` has now been adapted here to explicit edges too; keep
  this version local until pycompile's block-edge model is ported.
- **Verification is two layers**: `ir/verify.py` checks structure only — links,
  numbering, use lists, terminator placement — and knows nothing about
  machines. `mir/verify.py` owns the walk and interleaves the MIR checks
  (register constraints, ties, state types) with the generic ones. It also
  checks that every definition dominates its uses, and once the function is
  scheduled that it comes before them within a block. Use `describe_operation()`
  for an opcode and `ctx.block_name(block)` for block names in verifier messages.
  Other MIR diagnostics use `get_value_name(block)`; generic `describe_block()`
  identifies a block by its region position without importing MIR naming.
- **Printing is two layers** the same way: `ir/print.py` does the walk and calls
  out through `value_names`, `print_type` and `print_operand_type`;
  `mir_print/print.py` supplies register constraints and the function's own
  value names. The format lives entirely in the generic half, so both projects
  print alike.
- **LLVM constants are normalized by the parser**: a `ConstantInt` holds the
  signed value of its width (`i8 255` is -1; `i1` stays 0 or 1), a `ConstantFP`
  holds the encoding of its value in its own type's format rather than a
  Python `float`, and `zeroinitializer` of a scalar becomes that scalar's zero
  (`ConstantInt` 0, `ConstantPointerNull`, `ConstantFP` +0.0), so only
  aggregates yield `ConstantAggregateZero`. Create module-owned literals with
  `module.constants` (`llvm_ir/constant_pool.py`): equal typed scalar encodings
  and immutable literal graphs share one Value and its combined use list.
  Different literal spellings remain distinct. Reference-bearing expressions
  and aggregates stay unpooled because reference resolution can mutate their
  operands; direct constructors and temporary MIR builder payloads also have
  no uniquing guarantee. Do not mutate pooled contents or assume identity
  equality for those unpooled cases (doc/llvm_constants.md).
  `_parse_constant()` checks every constant
  against the type it is expected to have, the way LLVM's
  `convertValIDToValue()` does.
- **Generic MIR constants have native forms**: an integer is `I_IConst`
  (`IConstProperties`), a floating-point value `I_FConst` (`FConstProperties`),
  undef and poison `I_UndefValue` and `I_PoisonValue`, from LLVM-to-MIR
  transfer on; `I_Constant` keeps an LLVM payload only for the others
  (vectors, aggregates, null, constant expressions). Make constants with
  the builders of `isel/rewrite_utils.py` (`emit_iconst()`, `emit_fconst()`,
  `emit_constant()`, ...), in the block of the operation that reads them, or
  through
  `constant_operation_name()`/`constant_properties()`, and read them with
  `g.int_constant()`/`g.float_constant_bits()`; the parser and the verifier
  reject a scalar payload.
- **Function attributes are checked**: `x86_policy()` refuses a function
  with an attribute it does not know to handle or to be safe to ignore
  (`check_attributes()` in `x86/policy.py`), such as a stack protector. Add a
  new attribute to one of its lists with the reason, rather than dropping the
  check. `llpc` and `scripts/bench.py` compile without hardening for this.
- **Metadata is carried, not interpreted**: `llvm_ir/metadata.py` keeps
  `!DIFoo(...)` nodes as their name and fields, enough to parse and print them.
  Globals, functions, and instructions carry metadata attachments.
  Metadata objects compare and hash by identity and use `object.__repr__`;
  compare their explicit fields when content matters. The identity checks
  include metadata subclasses so a dataclass cannot silently change this.
- **MIR uses block arguments**: contrary to LLVM IR there are no phi
  operations. Isel maps each LLVM `Phi` to a `Block.arguments` entry, fed by
  operands on incoming block edges (see `_add_block_arguments` in
  `x86/isel/__init__.py`).
- **Invokes and landing pads**: an `invoke` is its call as terminator
  (after selection with the `INVOKE` shape): `outs[0]` normal, `outs[1]`
  its landing pad. There is no `landingpad` operation. LLVM-to-MIR
  transfer gives every invoke a landing-pad block of its own
  (`MIBlockProperties.landing_pad`, with what it catches as `actions`,
  printed `landing_pad(cleanup, catch @_ZTIi)`), which has that edge as
  its only in-edge and jumps on to the IR's landing block; the
  `landingpad` value is an argument of that block as its phis are. The
  pad's arguments arrive from the unwinder: before selection the
  exception value `{ptr, i32}` behind the state, after it the
  fixed-register ones (RAX, RDX). The edge feeds them ARBITRARY values
  (`mir/arbitrary.py`), and an edge operand of an ARBITRARY value is
  never transferred; do not replace such an argument by what its edge
  passes (`is_landing_pad()`). Other arguments are ordinary ones, such as
  those the allocator adds for values kept in callee-saved registers
  across the call. See doc/x86_isel.md.
- **Flag-register lifetimes must not overlap**: a flag register such as EFLAGS
  has a single physical instance and cannot reasonably be copied or spilled by
  the allocator. The scheduler moves a flag-defining operation closer to its
  consumer when another definition would overlap its live range. If movement
  cannot solve a conflict, it rematerializes flags locally or across blocks.
  Target hooks in `x86/flags.py` offer cheaper CMP/TEST computations and unfold
  memory comparisons while keeping each load in its original state chain.
  Unsupported recovery and unspillable block arguments are rejected.
  `UNSPILLABLE_REGISTERS` in `x86/regalloc.py` lists the registers this applies
  to.
- **Symbolic addresses**: `SymbolName` from `mir/symbol.py` distinguishes
  global symbol references from arbitrary strings in address operands and
  symbol-reference enumeration. Wrap decoded names at parser and LLVM-to-MIR
  boundaries. It is a `typing.NewType`, so runtime values remain strings;
  block labels, SSA names, and display text keep their existing types.
- **Unscheduled lists have no order**: before `SCHEDULED`, where an
  operation stands in `block.operations` means nothing, with one
  exception: the terminator is the last operation of its block
  (`Block.terminator()`, checked by `ir/verify.py`). Nothing may read
  any other position. A dump shows the definition order
  (`mir/definition_order.py`): every operation behind what it reads,
  effects along their state chain. New operations go in with
  `append_operation()` of `isel/rewrite_utils.py`, which the builders
  there use: at the end, in front of the terminator. Do not search a
  list for the place of an anchor. A pass whose result follows the order
  in which it visits operations, or that asks what stands behind what,
  calls `sort_into_definition_order()` first, and one that walks a use
  list for more than membership sorts what it finds by position: a use
  list holds the order its uses were made in.
  `test/mir/test_mir_roundtrip.py` compiles every input once more with
  the dump read back after each pass and fails if the assembly differs.
- **State values order side effects**: every block also carries a leading
  argument of `StateType`, and side-effecting operations take a state operand
  and produce a state result. This chain is what keeps loads/stores/calls
  ordered — CSE and scheduling rely on it, so a new side-effecting operation
  must thread state or it will be reordered incorrectly.
- **Generated files**: everything in `x86/gen/` (registers, instructions,
  subtarget features and each CPU's features and tuning), `asm2mir/gen/` and
  `llvm_ir/gen/` (the function attributes of intrinsics) is produced by `make generated` from LLVM tablegen JSON dumps and is
  gitignored; intermediate files go to `build/`. Don't edit them. `make` builds the dump itself with the Nix
  flake's `tablegen` package (`flake.nix`, pinned by `flake.lock`, currently
  LLVM 23); see `x86/llvmtables/README`. The same flake pins bench.py's
  compilers and DynamoRIO (doc/bench.md, "Toolchain"), which `make` never
  builds. An instruction gets at least the memory and
  side effects LLVM infers for it (from `-gen-instr-info`), and with them
  state; one that should not take state goes into `NO_STATE` in
  `x86/llvmtables/make_instruction_defs.py` with the reason, and a pseudo
  LLVM guesses side effects for that only loads into `LOAD_ONLY`.

## Git history

- Commit substantial completed chunks of work without waiting for a separate
  request to commit.
- Keep `main` history linear. Always rebase branches onto `main` before
  integrating them, and fast-forward `main`; never create merge commits.
- Use `git pull --rebase` when updating from a remote; do not use merge-based
  pulls.

## Commit messages

- If an AI assistant was used for substantial implementation work, include a
  `Co-authored-by:` trailer with its identity, for example
  `Codex <codex@openai.com>` or `Claude <noreply@anthropic.com>`.
- Commit messages may be verbose when that improves clarity.
- User preference: use detailed commit messages with bullet points in the body.
- User preference: do not mention routine/normal testing activity in commit
  messages.
- User preference: keep commit message line length to 80 characters.
- Do not use multiple `-m` options with `git commit`; write the commit message
  via a single message source (for example, an editor or `-F`).
