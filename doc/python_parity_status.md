# Parity with the Python port, `.ll` test sweep

State: Python `3b9f1be0` (`main`, includes the fixes of `claude2_lsr_bugs.md`),
Rust `rusty`. Run `scripts/compare_x86_strength_reduce.py --ignore-local-names`
over `~/dev/llparse/test/**/*.ll`: **483 of 502 files match** (up from 335 of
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
- New counter phis list the pipeline's original predecessors first, then blocks
  the pipeline created (Python reads the header's use list).

## Remaining differences

Python-side (documented in `~/lsr_python_bugs.md`, "Round 2"): dead preheader phi
kept (`x86/memory/out_of_bounds_store.ll`); undefined attribute group printed as
`#42` (`llvm_parse/misc_instructions.ll`); constants not folded
(`x86/emit/global_data.ll`, intended).

Parser-only, where Rust is stricter or follows LLVM (no LSR involved):
`llvm_parse/{calls,debug_records,exceptions,function_headers,globals}.ll`,
`x86/address/gep_symbolic.ll`, `x86/frame_layout/lifetime_coloring.ll`,
`unit/inputs/bench_{exec_fail,exec_image,processes,tail}.ll`.

Open in Rust (expansion placement; all formulas and costs agree in the loops
examined):

- `inputs/queens.ll`, `x86/emit/q2.ll`: Python hoists the
  setup of a loop nest's inner counter (`shl (zext %i), 2`, `add %i, 1`) out of the
  middle loop and reuses the existing `zext`; Rust builds both in the inner
  loop's preheader. Python's `_hoisted` leaves every loop whose blocks hold none of
  the operands, and `_cast` scans for an existing cast before hoisting.
- `inputs/heapsort.ll`: not traced yet; the first difference is `add nuw i32 %9, 1`
  (Python) against `add i32 %9, 1` (Rust), a dropped wrap flag on a reused counter
  update.
- `x86/vector/odd_casts_check.ll`: Python makes one integer counter
  `{-(a*b),+,1}` added to the pointer `%1` inside the loop; Rust folds the
  negated product into two pointer counters in the nest's preheader.
- `x86/loops/lsr_epilogue_resume.ll`: Python rebuilds the outer recurrence
  `{99,+,-1}<outer>` as a new phi where Rust reads the existing `sub`; Python picks
  byte-stride counters, Rust element counters (LLVM 23 agrees with Rust).

Python-side improvements found on the way are collected in
`~/python_improvements.md`.
