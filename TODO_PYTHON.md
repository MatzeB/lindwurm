# To send back to the Python repository

Things the Rust port needed that belong in `~/dev/llparse` and should go to the Python agent.

## Assembly trimming (`--asm=body`)

`cg_test.py` drops the framing lines (`.text`, `.globl`, `.p2align`, `.type`, `.size`,
`.Lfunc_end`) from the emitter's text with the `_FRAME_LINE` regex (`_emit_function`).

- [ ] Suggest doing the trimming in the driver / check code (where output blocks are compared)
  rather than in the emitter's output path: the emitter should always write the full assembly, and
  `--asm=body` should be a view applied by the caller. The Rust port currently mirrors Python
  (filter inside `emit_function` via `AsmWriter::asm_body`) and can move once Python does.

## Test inputs real LLVM rejects

`llvm-as` (LLVM 23.1.0) rejects two corpus files that Python accepts; Rust follows LLVM and fails to
parse them. Decide whether Python should stay lenient (then Rust needs the same fallbacks) or follow LLVM.

- [ ] `test/llvm_parse/function_headers.ll` line 51: `ptr brand_new_attribute %p`, `ptr newer(1, 2) %q`.
  Python's parser takes any unknown attribute word as a generic attribute ("attributes this parser has
  no keyword for"); LLVM: `expected ')' at end of argument list`.
- [ ] `test/llvm_parse/debug_records.ll` line 16: `uselistorder i32 %x, { 2, 0, 1 }` where `%x` has two
  real uses plus uses in `#dbg_value(!DIArgList(...))` records. Python seems to count the debug-record
  references (three indexes accepted); LLVM: `wrong number of indexes, expected 2`.

## Strength reduction: where Rust could do better than Python

Rust follows Python in both places today, so that the output is the same; the better behavior is
kept in the code and can be switched on once Python has it.

- [ ] LCSSA for values read behind several exits. Python's `form_lcssa`
  (`llvm_transform/loop_simplify.py`) declines when no single dedicated exit dominates a use, e.g. a
  value read behind the join of two exits (the `getc` result in `dfg_lex` of SPASS `dfgscanner.c`),
  and strength reduction then skips the loop. Rust's `form_lcssa` (`src/llvm_transform/linked_lcssa.rs`)
  closes such values with one phi per exit plus SSA reconstruction, as LLVM's LCSSA does; the LSR
  pipeline uses the restricted `form_direct_lcssa` only to match Python.
- [ ] Shifted phis and poison. `Recurrences._shifted` (`llvm_analysis/recurrence.py`) describes a phi
  that reads `{s + x,+,x}` one iteration late as `{s,+,x}` without looking at poison. Where the phi's
  own start has poison inputs the later values do not have, the phi recovers from poison after the
  first iteration and the affine description does not (it may be rewritten to arithmetic on the
  poison value). The fix would decline unless the start's poison inputs are among those of the
  update's start. Rust's `shifted` (`src/llvm_analysis/recurrence/analysis/phis.rs`) copies Python;
  the tests of the fix (`tests/fixtures/recurrence_poison_lag.ll`, `poison_recovering_lags_stay_opaque_*`,
  `a_lag_that_recovers_from_poison_*`) are ignored until it is ported.
- [ ] `sext i1 true` is 1. `ConstantInt` holds `i1 true` as 1 (`signed_integer(1, 1)`), and
  `Recurrences._compute_extended` extends a constant from that value: `describe_extended` of `true`
  read signed gives 1, where the sign extension is -1. Rust copies it (`constant_int` in
  `src/llvm_analysis/recurrence/analysis.rs`).
- [ ] Congruent phis in the loops around a reduced loop. Python merges congruent header phis
  only in the innermost loop it reduces (`_replace_congruent_phis()`). Doing it for every
  loop around a reduced one as well would help: in Ooura's `bitrv2` the outer loop keeps two
  counters `{0,+,1}` and `{1,+,1}` with an increment each, where one counter and its increment
  would do. Rust's `replace_congruent_ivs` (`src/llvm_transform/linked_congruent_ivs.rs`) takes any
  header; the pipeline calls it for the reduced loop only, as Python does.

## Strength reduction: poison and wrong-code findings

Found on Python `af583f58` (2026-10-17/18); all five re-checked and still present at `eeb7f74b`
(2026-11-24) with the reproducers `scripts/reproduce_python_*.py` named per entry, which drive
Python's functions directly (`--opt` is LLVM's `opt`). The fixtures are in `tests/fixtures/`.
Rust copies Python in all of them.

- [ ] Post-increment normalization makes the first value depend on a poison stride
  (`_normalized`, `Expander._add_rec`). `lsr_poison_exit.ll`: the phi is `{0,+,step}` and its first
  value is zero whatever `step` is; a use marked post-increment makes the recurrence
  `{-step,+,step}`, whose start `sub 0, step` is poison where `step` is. Reproducer: `reproduce_python_poison_stride.py`.
- [ ] `_optimize_max` does not look at which edge of the equality leaves the loop.
  `lsr_maximum_bounds.ll`, `wrong_edge`: `i == smax(1, n)` continues the loop there; rewritten to
  `i >= n` on the continuing edge the loop runs until the counter wraps (n = 1: two iterations and
  result 1 become result -64). Reproducer: `reproduce_python_maximum_edge.py --opt OPT`.
- [ ] `_replace_congruent_phis` picks the first of two phis with equal descriptions as the one
  that stays. `lsr_congruent_poison_initial.ll`: `a` starts at `(x - x) - 1`, `b` at -1; with `x`
  poison `a` is poison and `b` is not, and replacing `b` by `a` turns a defined result into poison. Reproducer: `reproduce_python_poison_lag.py`.
- [ ] `_rewrite_phi` expands in front of an invoke for a single-entry phi in its normal
  destination. `lsr_invoke_phi_edge.ll`: a formula that reads the invoke's own result is expanded
  before the invoke, so the value is used before it is defined (LLVM's verifier rejects it). Reproducer: `reproduce_python_invoke_phi.py`.
- [ ] `_generate_chain` takes a chain head with poison-generating flags. `lsr_chain_poison.ll`:
  the head is `mul nsw i32 %i, 2`, poison in the first iteration, where its own user freezes it;
  the links rewritten as head + 4 and + 4 are poison where the original stores were defined. Reproducer: `reproduce_python_chain_poison.py`.

## A callee's attributes count for a call of another function type

`has_function_attribute()` (`llvm_analysis/branch_probability.py`) takes the attributes of the
function a call names whatever the call's function type. LLVM's `CallBase::hasFnAttr()` reads them
through `getCalledFunction()`, which is null where the call's function type differs from the
callee's, so only the call's own attributes count there. Seen in corpus file `111bbde1`: `main`
calls `fatalf(ptr, i32, ...)`, defined as `fatalf(ptr, ptr)` with `cold noreturn`; Python weighs
the branch to the call's `unreachable` block as a noreturn call (2^-20), LLVM as plain unreachable
(0). Rust copies Python (`call_has_function_attribute` in `src/llvm_analysis/branch_probability.rs`).

- [ ] Take the callee's attributes only where the call's function type is the callee's.

## An invoke's `noalias` result is a pointer from anywhere

`_noalias_call()` (`isel/memory_disambiguate.py`) takes `call` and `builtin_call` only, so the
result of an `invoke` of a `noalias` function, such as `operator new[]` in a function with cleanups,
names no object; LLVM's `isNoAliasCall()` takes any call, `invoke` included. Seen in corpus file
`6ac363c1`, `NArchive::NTar::ReadItem`: two constant stores to a stack object are not merged past a
store into the new array. Rust copies it (`noalias_call` in `src/isel/memory_disambiguate.rs`).

- [ ] Accept `g.invoke` in `_noalias_call()`.

## A MOVBE store opens protected pointers

`select_store()` (`x86/isel/_isel_bswap.py`) matches the store's address with
`isel.match_address(pointer, ctx.data_layout)`, without the prepass's `protected` pointers that every
other memory access passes. A protected pointer plus a constant is then folded into each MOVBE store
(`movbe %ax, 248(%rdi)`) where the other accesses use the pointer kept in a register, which
`match_address()`'s own documentation says to avoid: the old base stays live beside the computed
pointer. Seen in corpus file `6be0ce3f`, `btQuantizedBvh::serialize`. Rust copies it
(`select_bswap_store` in `src/x86/select/intrinsics.rs`).

- [ ] Pass `protected` (and `open_shared`, as loads do) to the MOVBE store's `match_address()`.

## A masked access under a `zeroinitializer` mask is expanded lane by lane

`lower_masked_memory_masks()` (`isel/masked_memory.py`) reads its mask with `_constant_mask()`,
which only knows a `ConstantVector`: `<16 x i1> zeroinitializer` is taken for a variable mask and
`_expand_variable()` makes a branch and a load per lane, all behind false conditions, where the
access reads nothing and its result is the pass-through. Seen in `test/x86/vector/gather_shared_zeros.ll`
(69766988): three `llvm.masked.load.v16i32` with zero masks become 48 guarded scalar loads.
Rust copies it (`lower_masked_memory_masks` in `src/isel/masked_memory.rs`).

- [ ] Take `zeroinitializer` (and `ConstantAggregateZero` in general) for an all-false mask.

## One file for the adjustments of the TableGen dump

`scripts/generate_x86_tables.py` imports Python's patching of the dump
(`x86/llvmtables/make_instruction_defs.py`: `adjust`, `model_evex_like_vex`, `evex_pairs`,
`control_flow_shape`; `instruction_flags.py`) from the pinned `python/`, together with whatever
those modules import.

- [ ] Optional: move that patching into one self-contained module (standard library only, working
  on the dicts of `llvm-tblgen --dump-json`), so that the generator depends on one file instead of
  the repository's modules. Less pressing since `python/` is a pinned submodule and the build
  generates the tables from it.
