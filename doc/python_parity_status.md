# Parity with the Python port, `.ll` test sweep

State: Python `7d4170c8` (`main`, includes the fixes of `claude2_lsr_bugs.md` and c4bef629),
Rust `rusty`. Run `scripts/compare_x86_strength_reduce.py --ignore-local-names`
over `~/dev/llparse/test/**/*.ll`: **502 of 514 files match** (503 against Python with the dead-instruction patch) (up from 335 of
476 when the sweep started). Ignored Rust tests that pinned Rust-only behaviour
carry `#[ignore = "..."]` with the reason.

Behaviours made identical to Python (and LLVM 23) on purpose, each at a cost the
Rust port had avoided before:

- Reusing a header counter without a poison-safety check (`reuse.rs`).
- Post-increment reads keep the base recurrence; no rebase of `{a - s,+,s}`.
- Counters added to a global keep the use's pointer type (`null` start,
  `ptrtoint`).
- Split critical-edge blocks are placed in front of their target.
- `x86_strength_reduce` leaves functions with a non-64-bit index width alone;
  a function with only irreducible cycles still has its GEPs lowered.
- `FilterOutUndesirableDedicatedRegisters` runs before the search, with
  `DeleteFormula`'s swap-with-last order and, for large search spaces, the
  winner-register and same-scaled-register narrowing (supersets, collapsing
  unrolled code and merging uses outside the loop are not ported).
- Chain links add onto the counter (not onto `x + 0`), are emitted at their use,
  and still reuse a nearby identical instruction.
- Invariant arithmetic is hoisted into the loop's unique outside predecessor even
  when it can skip the loop (Python's `_preheader`), as Python does.
- New counter phis list the pipeline's original predecessors first, then blocks
  the pipeline created (Python reads the header's use list).

## Remaining differences

Python-side (documented in `~/lsr_python_bugs.md`, "Round 2"): dead preheader phi
kept (`x86/memory/out_of_bounds_store.ll`); undefined attribute group printed as
`#42` (`llvm_parse/misc_instructions.ll`); constants not folded
(`x86/emit/global_data.ll`, intended).

Remaining differences, each with a verdict (Python `7d4170c8`, after the agents' fixes
for the dead preheader phi, the `#42` group, the commuted `add`/`mul` scan, `_min_max` by
value and the kept compare values, which Rust follows). `x86/loops/lsr_epilogue_resume.ll`
matches when Python deletes the instructions its rewrite orphaned:

- `x86/loops/lsr_epilogue_resume.ll`: **IR-level difference only, benign.** The Python
  orchestrator reports that the backend removes such a dead instruction later (asm of
  heapsort, queens, short_rows is identical), and declined the whole-function sweep. It
  proposes feeding the operands of the instructions the rewrite replaces into the rewrite's
  own dead list instead, which would also remove this `and`. Rust's output equals
  Python's except for `%n4 = and %rem, -4`, which Python leaves dead after the rewrite
  (the same dead-instruction defect). Rust-side causes fixed on the way: the outer
  `{99,+,-1}` phi (Python's `remember_tested` skips every node with a recurrence),
  `CollectSubexprs` depth (Python deepens one level per add with several operands and
  keeps `@a + 4` whole at depth 2), and the compare-scale proofs (Python's per-register
  `_scalable_compare`, `_scaled_sum_fits`, `_loop_range` and the `nsw` address rule).
- `x86/emit/global_data.ll`: Python does not fold constant expressions (intended).

The other 11 files of the 511 do not reach the strength reduction on one side, so there is
no LSR output to compare. Per file:

| File | Side that fails | Reason | Resolution |
|---|---|---|---|
| `unit/inputs/bench_exec_fail.ll`, `bench_exec_image.ll`, `bench_processes.ll`, `bench_tail.ll` | Python | `unsupported function attribute naked` | Nothing to match; Rust accepts them. |
| `llvm_parse/function_headers.ll` | Rust | attribute keywords the reader does not know (`brand_new_attribute`, `newer(1, 2)`) | LLVM 23 rejects them too ("expected ')' at end of argument list"); Python's leniency is a test of the parser, documented in `claude2_lsr_bugs.md` 4c/4d. |
| `llvm_parse/debug_records.ll` | Rust | `uselistorder` with a wrong index count | LLVM's parser rejects it; Python drops the directive unchecked (documented there, 4f). |
| `llvm_parse/exceptions.ll` | Rust | `catchswitch` that is not first in its block | LLVM's verifier rejects it (4g). |
| `llvm_parse/globals.ll` | Rust | a bare `global i32 12` and a `DIGlobalVariable` whose `type:` is a tuple | LLVM 23 rejects both (4e). |
| `llvm_parse/calls.ll`, `x86/frame_layout/lifetime_coloring.ll` | Rust | declarations of the pre-3.6 one-argument `llvm.lifetime.start(ptr)` | LLVM auto-upgrades these forms; Rust's reader treats the name as the current intrinsic and rejects the call. Python keeps them as written. Not LSR; left as the one place where Rust is stricter. |

`x86/address/gep_symbolic.ll` used to be in this table; Rust now leaves a constant GEP with
symbolic indices typed, as Python does, and the file matches.

Python-side improvements found on the way are collected in
`~/python_improvements.md`.
