# llparse

An LLVM IR parser and experimental x86-64 backend, lowering `.ll` files through
instruction selection, scheduling and register allocation to assembly.

## Development setup

Enable the repository's Git hook in each clone, especially before letting coding
agents work on it:

```bash
git config --local core.hooksPath .githooks
```

The hook rejects updates to `main` whose history contains merge commits,
including fast-forwards to branches that already contain merges. Rebase onto
`main`, then integrate with `git merge --ff-only`; use `git pull --rebase` when
updating from a remote. Other branches and tags are unaffected.

This is a local guard: it depends on keeping the hook installed and enabled.

Python 3.12+ is required. Run the checks with:

```bash
bash scripts/lint.sh
bash scripts/test.sh
```

Parallel tests are grouped by file so module-scoped compiled libraries are
built once per fixture parameter. For just the unit tests, run
`uv run pytest -q -n auto test/unit ir/tests`. Override the worker count with
`LLPARSE_PYTEST_JOBS` when using the test script, or `-n` with pytest.

See [AGENTS.md](AGENTS.md) for the development conventions and
[doc/](doc/README.md) for the backend design notes.

## Layout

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

Entry points, all usable directly on `.ll` files:

| Script | Purpose |
|---|---|
| `cg_test.py` | LLVM/MIR pass driver and assembly emission; `--run-pass`, `--start-*`, `--stop-*`, and standalone captures (doc/mir_tests.md) |
| `simplify_test.py` | Print simplified generic MIR; `--combinespec` checks the rules against combinespec's examples |
| `scripts/bench.py` | Build, check and time llvm-test-suite programs or `.ll` files with our backend and `llc -O3`, or two checkouts against each other, and C/C++ programs with the flake's GCC 15.3.0 too (`-c gcc`); pinned `perf stat`, averaged over code offsets; clang, clang++ and llc from the root flake's pinned LLVM 23.1.0 (`--toolchain llvm21`, `path` or `path:DIR` for others), DynamoRIO, from the same flake, the default instruction profiler (`--profiler callgrind` or `bolt` selects alternatives); `--instruction-db` records the selected profiler's per-instruction counts in DuckDB (`uv run --group bench`) (`--help`) |
| `scripts/bench_diff.py` | Compare executed or static instruction classes per function between benchmark configurations or IR compiled with two checkouts, with gaps to llc (doc/bench.md) |
| `scripts/lsr_compare.py` | Compare our strength reduction decisions with those of an `opt` built with assertions (`LSR_OPT=...`), loop by loop |
