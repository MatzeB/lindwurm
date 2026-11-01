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

Remaining differences, each with a verdict. The Python verdicts were checked by
patching a scratch copy of Python (`~/lsr_python_fixes.patch`) and running
`scripts/compare_x86_strength_reduce.py --python-root <copy>`:

- `inputs/heapsort.ll`: **Python should change** (confirmed). With `_min_max` comparing
  constants by value (`llvm_analysis/recurrence.py`) and `Select` added to the removable
  instructions, plus a function-wide `_delete_dead` after the rewrite, Python's output
  equals Rust's, for this file and for a reduced loop with a `zext(smax(n + 1, 3))` bound.
  Before the patch Python kept the original `add nuw` chain because it did not see the
  `smax`, and left the dead `add` of the outer loop.
- `x86/vector/odd_casts_check.ll`: **Python should change** (confirmed). Making
  `_scan()` in `lsr_expand.py` try the swapped operands of `Add` and `Mul` makes Python
  reuse the program's `mul` and `sub` as Rust does; the file then matches.
- `x86/loops/lsr_epilogue_resume.ll`, two separate causes:
  - the `ymm` loop: **Python differs from LLVM 23 and Rust** (confirmed). Python's
    `_fits_over_loop` proves from the trip count that `32 * zext(... /u 8)` fits, so it
    scales the exit compare by 4 and uses byte-stride counters `{0,+,32}`. With that
    proof disabled in the scratch copy Python picks the element counters Rust and LLVM
    pick. Whether the extra proof is wanted is Python's call; the output is shorter
    (no `shl` per iteration) but unlike LLVM's.
  - the outer recurrence `{99,+,-1}<outer>`: fixed in Rust. Python builds a new phi
    because `remember_tested` skips every node containing a recurrence, an enclosing
    loop's included; Rust now does the same.
  - the `xmm` loop: **Rust is wrong**, cause not found. Both sides keep formula lists of
    the same sizes and Rust rates its own pick at (insns 1, regs 4, setup 12) against
    Python's (1, 3, setup 5) from the same candidates, and LLVM 23 keeps the element
    counter like Python. Python's pick is `reg(4 * zext(...)) + -1*reg({%s,+,4})`,
    `reg(%colk) + 4*reg({%s,+,4})` and `reg(@a + {4,+,804}<outer>) + 4*reg({%s,+,4})`
    (the outer phi exists, so it is free). Rust's store-use filter keeps a `+4` offset
    variant (`#52`) and drops the equivalent plain one (`#42`) that Python's best needs.

Python-side improvements found on the way are collected in
`~/python_improvements.md`.
