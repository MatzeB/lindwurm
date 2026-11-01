# Parity with the Python port, `.ll` test sweep

State: Python `3b9f1be0` (`main`, includes the fixes of `claude2_lsr_bugs.md`),
Rust `rusty`. Run `scripts/compare_x86_strength_reduce.py --ignore-local-names`
over `~/dev/llparse/test/**/*.ll`: **474 of 502 files match** (up from 335 of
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

Open in Rust (formula choice or expansion shape; the cost totals of the loops
checked so far agree, so these look like tie-breaks between equal-cost
formulas): `x86/loops/lsr_epilogue_resume.ll` (Python picks byte-stride
counters `{0,+,32}`, Rust element counters with `shl`; LLVM 23 agrees with
Rust there), `x86/address/offset_tree_check.ll` (Rust folds an immediate into
the counter start, Python keeps it in the address), `inputs/{heapsort,queens}.ll`,
`x86/emit/q2.ll`, `x86/arith/{bit_idioms,fp_conversion_memory,frem}_check.ll`,
`x86/calls/no_plt_check.ll` (Rust hoists `@sym + 8` as setup, Python keeps
`@sym + reg - 8` in the address), `x86/conditions/cmov_conversion.ll`,
`x86/regalloc_loops/regalloc_loop_constants_check.ll`,
`x86/vector/{odd_casts,transpose,variable_shifts}_check.ll`.
