# Port plan: llvm2mir and the test driver

Reference: Python `isel/llvm2mir.py` (857 lines) with `isel/state.py`, `isel/calls.py`,
`isel/infinite_loops.py`, `llvm_analysis/branch_probability.py`, `mir/state_join.py`,
`mir/arbitrary.py`, and `cg_test.py` for the driver. Milestone 1 of the generic MIR
(`doc/generic_mir_port_plan.md`) is done: the generic dialect parses, verifies and prints
identically to Python for the 284 non-x86 `.mi` files.

## Oracle

`cg_test.py --stop-after=isel.llvm2mir.llvm2mir X.ll` prints the generic MIR of each
function. 510 of the 514 `.ll` files below `test/` produce output (about 200k lines; the four
failures are Python errors on `test/unit/inputs/bench_*.ll`). The Rust result must match byte
for byte; the stages before it (`x86_strength_reduce`) are the existing LSR port, which
matches Python for 502 of 514 files, so differences from that stage are tracked separately.
Operation frequency in the oracle (descending): iconst, call, global, icmp, load, return, add,
store, constant, gep, br, and, state_join, fconst, arbitrary, zext, select, builtin_call,
ptr_add, then a long tail (vectors, atomics, EH, switch, inline asm, indirect_br).

## Driver

`src/bin/cg_test.rs` mirrors the part of `cg_test.py` that exists in Rust:

- input `.ll`: parse, `x86_strength_reduce` per defined function, `llvm2mir`, print (stages
  after `llvm2mir` are not ported; `--stop-after` for them is an error);
- input `.mi`: parse, verify, run the `--run-pass=` list (only the empty list for now), print;
- `--function`, `-o`, `--list-passes`, RUN header options;
- `--check` / `--update` with the output blocks of `mir/output_blocks.py`
  (`// ```output` fences, `.err` file, unified diff), so `.mi` tests with a RUN line whose
  passes are available can run.

## llvm2mir slices

Each slice is compared against the oracle with a script that counts exactly matching files;
the difference is in the commit message.

1. Skeleton: function, blocks, block arguments, state chain (`state.rs`), return/br,
   constants (`iconst`, `global`, `constant`, `undef`, `poison`, `fconst`), arithmetic and
   casts, `icmp`/`select`, branch probabilities (`llvm_analysis/branch_probability.rs`),
   end-infinite-loops, data block (closure of referenced declarations and globals).
2. Memory: load, store, gep/ptr_add, alloca, parallel loads, constant-global loads,
   state-free calls.
3. Calls: `call`, `builtin_call`, `inline_asm_call`, callee properties, ABI attributes,
   `invoke`/EH, `switch`, `indirect_br`, `thread_local`.
4. Vectors, aggregates, atomics, remaining rare operations, strictfp / lifetime validation.

LLVM types and constants stay canonical text in MIR (`Type::Llvm`, `DataValue`), as decided
in the generic MIR plan; the llvm_print type and constant printers produce them.

## Status

The transfer, the driver (`llparse::driver`, binary `cg_test`) and the data block are done for
the cases of the test corpus: `scripts/llvm2mir_compare.py WORKDIR` reports 519 of 527 `.ll`
inputs byte-identical to Python's `--stop-after=isel.llvm2mir.llvm2mir` output (at Python
2500084e, after its constants were unified), 4 that the LLVM reader rejects (they are not valid
for it), and 4 that Python itself fails on (519 + 4 + 4 = 527 files). `tests/llvm2mir_golden.rs` keeps 20 of the
identical ones (chosen to cover every operation and property) as regression tests;
`tests/driver.rs` covers pass selection and RUN headers.

Calls of intrinsics are state-free by the attributes LLVM gives them by name. Python's table
(`llvm_ir/gen/intrinsics.py`, LLVM 23) is copied to `src/llvm_analysis/python_intrinsics_table.rs`
by `scripts/generate_python_intrinsic_attributes.py`; the native IR keeps its own LLVM 21 table,
whose per-parameter attributes the LLVM 23 intrinsics no longer fit (`llvm.lifetime.start` lost
its size parameter).

Constants: integer and floating-point literals are one `g.iconst`/`g.fconst` per type and
value in a function (LLVM's are unique), everything else (`ptr null`, `poison`, vectors,
expressions) one definition per use.

Python's declarations are kept as written (`ParseOptions::python_declarations`): no `immarg`
markers or default attributes added, no refresh of the memory intrinsics' attributes. LSR
names are made unique after the pipeline in creation order, as Python's `Namer` does
(`llvm_passes::uniquify_new_names`), and a byte-offset add made by a pass is marked
(`GepProperties::ptr_add`) so that it becomes `g.ptr_add`, where an `i8` GEP of the input stays
`g.gep`.

`cg_test --check` / `--update` (with `--preamble` / `--postamble`) work on `.mi` tests as in
Python: `mir::output_blocks` is the port of `mir/output_blocks.py`, `driver::check_output_blocks`
the file handling (`FILE.err` after a failed check, update through a temporary file). Checked
against Python on a test with a stale, a missing and an out-of-place block: same diff, same
`.err`, same updated file. No `.mi` test of the corpus can run yet, since almost all need a pass
after `llvm2mir`.

Not yet: MIR passes, the stages after `llvm2mir`.

## Rewrite framework (`src/isel/rewrite/`)

Port of `isel/rewrite.py`, `rewrite_utils.py`, `matchers.py` and `split_block.py`, for the passes
after `llvm2mir` (first `x86_rewrite_libcalls`):

- `RewriteContext<X>`: the MIR `Context`, the function, the module's data blocks (for
  `declare_function`), the target's extra state `X`, and lazily the block names.
- `Rewrites<X>` / `rewrites_of(Vec<RewriteRule<X>>)`: rules by opcode in a dense table indexed
  by opcode id, callee rules (exact, by prefix, non-overlapping) found by one cached name
  lookup and tried before the call's opcode chain. `apply_rewrites` (per-block snapshots,
  optional fixpoint), `rewrite_calls` (one snapshot of the calls), `rewrite_operation`; a rule
  that renames its operation hands it on, cycles are an error.
- `matchers`: the queries on `&Context` and ids; value types are the structured view
  `mir::LlvmType` of the MIR text (`LlvmType::from_mir_text`, `mir_text`).
- `builder`: `cx.build(op)` returns an `Emit` that is chained (`.ty`, `.operands`, `.state`,
  `.before(anchor)` / `.at_end(block)`, `.like(op)`, `.fields(..)`, `.emit()`); fields are typed
  setters on `Fields` (`Fields::new().function_type(&ty).num_arguments(1).pred(..)`, no field
  names or quoted type text in rules). Also `as_value` for constants, `cx.constant_before`,
  `replace_pure`, `replace_call`, `set_operand`, `update_fields`, `specialize_call`.
- `RewriteContext` methods for the common queries (`result`, `input`, `call_arguments`,
  `callee_name`, `value_type`, `block_of`) and for control flow: `branch` (condition,
  successors with their arguments, weights), `move_to_block`, `new_block`, `split_after`.
- `split_block::split_after`, with `mir::state` (`join_states`, state queries) shared with
  `llvm2mir`.

Differences from Python: a payload that is an LLVM `Function` object is a symbol name here, so
`direct_callee` takes any global as a function (a call through a global variable is not told
apart); `constant_source` and the declaration queries (`function_declaration`, `noundef_argument`)
wait for the rules that need them, with the data module.

## `x86_rewrite_libcalls` (first pass after llvm2mir)

`cg_test --stop-after=x86.isel.call_rewrites.x86_rewrite_libcalls` matches Python for all 519
inputs the transfer matches. Two families run in order, each with its own call snapshot:

- `isel/partial_libcalls.rs`: sqrt and the roundings.
- `isel/memcmp.rs` (port of `isel/memcmp.py`): `memcmp`/`bcmp` of constant size into loads and
  comparisons (equality in one block, one load per side, or a block per load). The policy comes
  from `x86::policy::X86Policy::from_attributes` (the function's attribute text: `target-cpu`,
  `tune-cpu`, `target-features`, `minsize`) and `x86::features` (tables generated by
  `scripts/generate_x86_features.py` from Python's `x86/gen/features.py`).
  `isel/constant_bytes.rs` reads constant globals' bytes (`llvm_ir/constant_bytes.py`);
  `matchers::constant_source` finds the global and offset behind a pointer (a global, or
  `g.ptr_add` of it; a constant expression addressing a global is not looked into yet).
  The module's data layout is `RewriteContext::layout` (the header's, with the data's types).

Python's `intrinsic()` helper defines the callee's address at the end of the block even when the
call goes in front of an anchor; the port does the same, since the output shows it.

## Passes after llvm2mir: status

Each pass is checked against Python with `scripts/llvm2mir_compare.py WORKDIR --stop-after=PASS`
(the whole pipeline from the `.ll` file) or with `--from-stage=PREVIOUS` (the pass alone on
Python's own output of the stage before it, compared with Python's `--run-pass` on that file).
The second form lets a pass be ported without the passes before it. Golden fixtures of both forms
are in `tests/fixtures/{rewrite,rewrite_tail,rewrite_memory,mir_passes}`; the tests are
`tests/rewrite_passes.rs` and `tests/mir_passes.rs`.

| Pass | Files matching Python |
|---|---|
| `x86_rewrite_libcalls` (sqrt, rounding, memcmp) | 519 of 519 |
| `duplicate_returns_for_tail_calls` | 519 of 519 |
| `x86_rewrite_memory_calls` (memory intrinsics, masked accesses, gathers) | 519 of 519 |
| `remove_unread_loads`, `cse_constants` | 514 of 522 (the rest do not parse as MIR) |
| `lower_x86_switches` (planner, bit tests, jump tables, value computation) | 518 of 523 |
| `lower_wide_integers` | 501 of 527 |
| `lower_x86_selects`, `split_x86_conditions` | 501 of 527 |
| `lower_x86_mir` | 517 of 527 (the other 10: 4 do not parse as MIR, 6 fail in Python) |
| the chain up to `legalize_scalar_operations`, functions without vectors | 376 of 376 files without vectors (141 files use vectors) |
| `plan_x86_abi`, `legalize_scalar_types`, `materialize_x86_abi`, `legalize_scalar_operations` (scalar boundaries only; run together) | 511 of 527 |

Not ported yet, in pipeline order: `legalize_x86_vectors`, the rest of `lower_x86_mir` (see below), the ABI for
aggregates, variadic calls, stack arguments, vectors and wide integers (only scalar register
boundaries are planned, as in Python's first slice).

The x86 dialect so far has the preparation operations `float_neg`, `float_abs`, `float_sign`,
`float_or` and `fptoui64` (`src/mir/x86_ops.rs`); x86 features and the per-function policy are in
`src/x86/{features,policy}.rs` (the feature table is generated by
`scripts/generate_x86_features.py`).

Input a MIR file is read as: the first data block is written as the functions need it when the
first one is done (Python writes it then), later functions get blocks of their own with what is
new (`driver::run_mir`).

`legalize_x86_vectors` runs only on functions without vectors (`driver::function_has_vectors`);
vector code is the one thing left in the generic selection passes. `relative_load` and
`widen_signed_byte_compose` (`rewrite_generic_mir` rules) and `combine_byte_accesses` have not
shown a difference in the tests, but are not ported.

Register constraints are `Type::Fixed(inner, Constraint { register, extension })` (printed
`i32[x.rdi,signext=32]`) and operand constraints `Type::Register` (`%x:x.rdi`); the ABI plan lives
on `MIFunction::abi_plan` between planning and materialization, so those two passes only run
together on a function.

## Vector legalization: what is ported and what is left

Ported (`src/x86/{vector_legalize,vector_policy,vector_actions,vector_ymm,ymm_shuffle,vector_masks,
integer_minmax}.rs`, `src/isel/{vector_legalize,vector_components,vector_masks,vector_intrinsics}.rs`):
type actions and pieces, the x86 operation actions (expand, stack, unroll) and YMM pieces with their
shuffle plans and costs, the connected vector graphs and the engine that splits, widens and unrolls
them (parts, lanes, chunks, loads and stores of widened pieces, masked pieces, narrowed loads,
transposes, reductions of pieces, stack slots), `lower_vector_masks` and
`lower_masked_memory_masks`, `lower_wide_integer_bitcasts`, the vector intrinsic expansions
(ordered reductions, last active lane, `cttz.elts`, overflow arithmetic), sub-byte memory, dword
conversions, step casts, narrowing of truncated arithmetic, truncations as shuffles, the expansion
of reductions, min/max and abs, the join of `movmsk` pairs, and the removal of unused constants.
The stage runs for vector code only with `LLPARSE_PARTIAL_VECTORS=1`; compare with
`scripts/llvm2mir_compare.py WORKDIR --stop-after=x86.isel.vector_legalize.legalize_x86_vectors
--from-stage=x86.isel.call_rewrites.x86_rewrite_memory_calls` (494 of 527 match; 21 differ, 7 stop
at an unported path, 4 do not parse as MIR, 5 fail in Python).

Left:
1. `zero_test_rules` (x86/isel/zero_tests.py), `R_COMPOSE_SHUFFLE_CHAINS` (isel/shuffle_chains.py),
   `word_product_rule` / `word_high_product_rule` (x86/isel/integer_multiply.py),
   `R_REDUCE_WITHOUT_PERMUTATIONS` (isel/permuted_reductions.py), `vector_round_rule`.
2. `form_saturating_arithmetic` and the saturation expansions (isel/vector_saturation.py), and the
   clamp analysis of `folded_saturation_only` (stubbed as never folded).
3. `_lane_bound_masks` (the masks `lower_vector_masks` must leave), `require_vector_features`.
4. Vector constants that are expressions other than GEPs (`constant_lane`).
