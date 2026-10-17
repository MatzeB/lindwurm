# General strength-reduction port

Reference: Python llparse at `25e56113b6db2ba06884855ef1eb7b9d163d6f68`,
especially llvm_analysis/recurrence.py, isel/lsr_formula.py,
isel/strength_reduction.py, isel/lsr_expand.py and x86/strength_reduction.py.
The Python checkout is read-only. Further IR changes should serve this port's
concrete needs; a complete LLVM verifier is not a prerequisite.

## What currently runs

The native x86 entry point runs scalar GEP lowering, loop preparation, LCSSA,
selected countdown/scaled-address rewrites and temporary-PHI cleanup. Those are
working subpasses; the general formula/cost solver is still unported. Textual API
removal is complete and this port uses only the module-owned LLVM value graph.

The curated Python comparison last retained 18/19 exact matches after ignoring
local names, with only equivalent data-layout spelling remaining. The historical
broader 24-case sample had 3 matches, 20 mismatches and one Python-unsupported
case. Those numbers do not establish general strength-reduction parity.

## Implementation order and checks

1. **Shared recurrence algebra — started.**
   `llvm_analysis::recurrence` now provides canonical modular Linear forms,
   opaque native values, whole-form sign/zero extensions, scaling, addition,
   truncation and Python's exact signed stride quotient. Terms live in one
   context-owned arena with stable ordering and checked context ownership.
   The context borrows the module during analysis and can move its ExpressionData
   out for expansion after releasing the borrow. Native pointer widths follow the
   target layout. The 588 pinned Python expectations cover widths 1–257 and
   widening beyond them, signed boundaries, cancellation and quotient failures.
   This is the initial scalar algebra, not the complete Python term catalogue.

2. **Per-loop expression analysis — next.**
   Add Expression (type, start, step, pointer base), invariant/variant queries,
   memoization and provisional PHI handling. Describe native add/sub, constant
   mul/shl, truncation and pointer arithmetic first, including symbolic strides
   and updates expressed through several instructions. Then complete invariant
   products, quotients/masks, min/max, guarded/no-wrap extensions and enclosing
   loop recurrence terms. Compare descriptions with Python before rewriting IR;
   unknown expressions must remain explicit rather than becoming false facts.

3. **Interesting uses and exit preparation.**
   Port collect_uses and typed use/fixup categories with precise OperandIds and
   native reverse-use ordering. Port post-increment exit handling, maximum and
   shadow-IV preparation. Compare use order, expression, offset and post-inc
   decisions, not only final printed functions.

4. **Formulas and x86 policy.**
   Port register operations, Formula, legality and Cost, followed by all candidate
   generators and filtering/narrowing heuristics. The x86 policy needs address
   legality, immediates, cost ordering, APX register-count and fusion options;
   full instruction/register definitions are not needed for these hooks.

5. **Search and native expansion.**
   Port baseline costing and pruned selection, then materialize selected formulas
   through owned expression plans and native graph editors. Preserve pointer
   bases, integer widths, PHI edge semantics and native use identities. Expansion
   must place invariants/recurrences correctly, reuse computations and handle
   PHI-edge splitting. Replace selected-pattern execution with the general path
   when the corresponding Python behavior is covered.

6. **Cleanup and broad differential parity.**
   Complete chains, congruent-IV/exit-value cleanup and remaining preparation.
   Compare intermediate plans and final parse/pass/print results over Python's
   tests, the LLVM checkout and ~/llparse_bench_state. Classify unsupported
   syntax/version cases separately. Record confirmed Python defects in
   python_bugs.md and preserve explicit differences rather than forcing parity
   by reproducing invalid transformations.

## Reproducible algebra expectations

Run Python llparse's interpreter:

```sh
~/dev/llparse/.venv/bin/python scripts/generate_recurrence_algebra_expectations.py --check
```

The TSV and manifest in tests/fixtures record the Python revision, direct source
hashes and output hash. Normal cargo tests read the committed expectations and
need neither Python nor LLVM. Native tests also independently evaluate modular
arithmetic/extensions, check context ownership and layout, build/drop 8,192
nested extension terms and exercise the owned handoff to mutable IR clients.
No solver/output coverage improvement is claimed by this algebra-only chunk.
