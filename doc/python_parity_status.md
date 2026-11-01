# Parity with the Python port, `.ll` test sweep

State: Python `3b9f1be0` (`main`, includes the fixes of `claude2_lsr_bugs.md`),
Rust `rusty`. Run `scripts/compare_x86_strength_reduce.py --ignore-local-names`
over `~/dev/llparse/test/**/*.ll`: **485 of 502 files match** (up from 335 of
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

Parser-only, where Rust is stricter or follows LLVM (no LSR involved):
`llvm_parse/{calls,debug_records,exceptions,function_headers,globals}.ll`,
`x86/address/gep_symbolic.ll`, `x86/frame_layout/lifetime_coloring.ll`,
`unit/inputs/bench_{exec_fail,exec_image,processes,tail}.ll`.

Remaining differences, each with a verdict (the Python entries are in
`~/lsr_python_bugs.md`):

- `inputs/heapsort.ll`: **Python should change.** `_min_max` compares constants by
  identity, so `select (icmp sgt x, 3), x, 3` is not an `smax` there; the bound is kept
  as an opaque `zext` and the original `add nuw` survives. Rust (like LLVM) sees the
  `smax` and rebuilds the bound without `nuw`. Python also leaves a dead `add`.
- `x86/vector/odd_casts_check.ll`: **Python should change.** `_scan()` is not
  commutative; Python rebuilds `mul %n, %a` and `sub 0, ...` next to the existing
  `mul %a, %n`. Rust reuses the product.
- `x86/loops/lsr_epilogue_resume.ll`: **no change on either side agreed.** Python
  rebuilds the outer recurrence `{99,+,-1}<outer>` as a new phi (LLVM 23 does too);
  Python picks byte-stride counters where Rust and LLVM 23 pick element counters.
  Tracing the stride choice needs Python's formula lists for the nest; open in Rust.
Python-side improvements found on the way are collected in
`~/python_improvements.md`.
