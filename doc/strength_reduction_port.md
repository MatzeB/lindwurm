# General strength-reduction port

For the current completion criteria, source-reuse boundaries and fast iteration
procedure, see [strength-reduction development](strength_reduction_development.md).

Reference: Python llparse at `af583f584cd339bab94fe36ddfd19d3b73b85670`,
especially llvm_analysis/recurrence.py, isel/lsr_formula.py,
isel/strength_reduction.py, isel/lsr_expand.py and x86/strength_reduction.py.
The Python checkout is read-only. Further IR changes should serve this port's
concrete needs; a complete LLVM verifier is not a prerequisite.

The analysis, range, register, use, seven-stage candidate, solver and native-pass
oracles now use this fixed revision. Historical bug reproducers retain the
original `25e56113` pin, available at `~/dev/llparse_reference_25e56113`.
See [Python fix status](python_bugs.md#fix-status-2026-10-17).

## What currently runs

The native x86 entry point runs scalar GEP lowering, loop preparation, LCSSA,
countdown/scaled-address rewrites, rotated exit-test preparation, all eight
candidate stages, provisional
selection, verified formula application, temporary-PHI cleanup and DCE.
`run_lsr_pipeline` exposes policy and selection-budget arguments; the x86
wrappers use default policy/options. `run_lsr_stages` retains the independently
callable pattern subpipeline. Textual API removal is complete; both paths use
the module-owned LLVM value graph. Automatic chain expansion, invariant fixups
and exit-value rewriting also run. Unsupported control-flow preparation and
remaining final-output differences still prevent full Python pass parity.

The current Python inline comparison has 6 exact matches and 17 output
differences across 23 cases after ignoring local names, with no unsupported
cases or failures. Several differences are only PHI input/equality operand
order; others involve counter phases, extra counters, formula choices or more
aggressive dead-code removal. The pinned 46-function corpus transforms and
LLVM-verifies. Establishing ordinary reads before post reads added one difference
consisting only of independent instruction order; the raw count is intentionally
not normalized for that. These checks do not establish general parity.

`compare_strength_reduction_unit_sources.py --ignore-local-names
--classify-operand-order --output-dir /tmp/lsr-comparison --rust-binary PATH`
keeps the exact counts and separately classifies differences explained solely
by PHI incoming-pair order or symmetric `icmp eq/ne` operand order. Eight of
the seventeen inline differences meet that narrow check, leaving nine other
cases. It does not reorder instructions, remove dead code, adjust attributes
or normalize counter phases. Saved case directories contain the input, both
canonical outputs and raw Rust output/stderr; report.json records the reference
revision. `check_lsr_comparison_normalization.py` checks positive permutations,
negative graph changes, use indices and idempotence.

Final per-function comparison across the 17 pinned candidate fixture files
covers 46 functions: 14 exact matches, 4 additional operand-order-only matches,
28 other differences, no unsupported cases or failures. Many remaining cases
contain stronger Rust DCE or different equivalent counter phases; none of those
are automatically classified as matching. This broader comparison exposed the
delayed-source-PHI counter retention fixed below.

For real-world modules, `--rust-roundtrip PATH/llvm_roundtrip` explicitly starts
the Python pass from the verified native reader/printer output. This separates
reader normalization (data-layout spelling, installed intrinsic attributes,
legacy syntax upgrades) from pass behavior. Rust still transforms the original
input. The default comparison remains unchanged, and artifacts retain both the
original input and `normalized-input.ll`; the report records this mode.

An evenly spaced sample of 30 benchmark files at most 20,000 bytes, checking up
to three definitions per file, covers 55 functions: 42 exact, 3 further
operand-order-only, 10 remaining differences, no unsupported cases/failures.
All 55 raw Rust outputs LLVM-verify. The same sample without reader normalization
has 55 raw mismatches, including parser spelling/default differences; the
normalized numbers measure the pass comparison, not whole-pipeline equality.

The larger sample (100 evenly spaced files at most 50,000 bytes, up to two
definitions per file) exposed two enclosing-loop expansion failures. With the
conditional-entry fix below it covers 151 functions: 98 exact, 6 further
operand-order-only, 47 remaining differences, zero unsupported cases/failures.
All 151 Python outputs and all 151 raw Rust outputs independently LLVM-verify.

## Implementation order and checks

1. **Shared recurrence algebra — started.**
   `llvm_analysis::recurrence` now provides canonical modular Linear forms,
   opaque native values, whole-form sign/zero extensions, scaling, addition,
   truncation and Python's exact signed stride quotient. Terms live in one
   context-owned arena with stable ordering and checked context ownership.
   The context borrows the module during analysis and can move its ExpressionData
   out for expansion after releasing the borrow. Native pointer widths follow the
   target layout. The 924 pinned Python expectations cover widths 1–257 and
   widening beyond them, signed boundaries, cancellation and quotient failures.
   Invariant products now flatten nested products, retain sums as factors and
   extract common factors. Unsigned quotients, contiguous masks and signed/unsigned
   min/max and enclosing-loop recurrences now have typed forms.
   Algebra operations can intern terms during canonicalization and therefore
   take a mutable expression context.

2. **Per-loop expression analysis — started.**
   LoopRecurrences now describes Expression (type, start, step, pointer base),
   with shared algebra, per-loop caches and iterative provisional-PHI evaluation.
   It handles symbolic strides, multi-instruction updates, agreeing multiple
   entries/backedges, equivalent nonheader merges, add/sub/disjoint-or,
   constant/invariant mul, shl, truncation, invariant extensions, ptrtoint and scalar byte
   GEPs with matching pointer/index widths. describe_any retains opaque terms;
   describe filters loop-local opaque terms. has_zero_step, has_variant_terms and
   is_loop_invariant distinguish modeled progress from unmodeled local values.
   The 381 ordinary Python reference descriptions are checked in both query orders;
   native 8,192-instruction update evaluation is stack safe (Python PY-008).
   Invariant min/max intrinsics and ordered compare/select forms are modeled.
   Enclosing header PHIs now become explicit recurrence terms, with outside-in
   iterative analysis and pointer bases preserved. Range queries now provide
   entry guards, conservative maximum backedge counts and mathematical bounds
   for all current term kinds. Sign/zero-extended reads now use typed nsw/nuw
   arithmetic proofs and bounded recurrence ranges. Single-backedge shifted
   PHIs now retain independently modeled strides and pointer bases. Next port
   interesting uses, adding further nonnegative refinements where needed. General GEPs
   still belong to preparation; unmatched expressions stay opaque rather than
   becoming false affine facts. The new analysis is not wired into pass execution.

3. **Interesting uses and exit preparation — started.**
   llvm_analysis::iv_users now collects counter users over native reverse links,
   ordered by reverse function layout, with precise OperandIds and processed
   instruction sets. Repeated operands retain separate slots in one user/value
   record. lsr_uses now classifies post-increment reads, exact memory roles,
   compare-to-zero expressions and PHI-edge placement. Native register arithmetic,
   immediate extraction and target-aware fixup grouping are now available.
   Exit-condition, maximum and shadow-IV preparation remain. Compare expression,
   offset and post-inc decisions as well as use order and final functions.

4. **Formulas and x86 policy.**
   Basic register arithmetic and x86 address/immediate legality hooks are present.
   Register decomposition, exact division, typed Formula, initial matching and
   target legality and eight reuse stages, including compare rescaling, widening
   and cross-use offsets, are available. Compare rescaling proves equivalence of
   the whole zero comparison; its even-factor proofs currently require ranges.
   Keep costs provisional: cost tuning and detailed target modeling are deferred until more of the x86 backend exists. Full instruction/
   register definitions are not needed for the current legality hooks.

5. **Search and native expansion.**
   Use a minimal baseline ranking and selection, then materialize selected formulas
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


## Inspecting value descriptions

Build and run `recurrence_descriptions FILE.ll` to inspect named scalar values
for each loop. Output identifies the function/header/value and shows variant-term status,
pointer base, start and step;
names are used only for this diagnostic output. Term order in comparison output
is normalized by diagnostic names rather than arena allocation IDs.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example recurrence_descriptions
../llparse_rusty_protocol_target/debug/examples/recurrence_descriptions tests/fixtures/recurrence_expressions.ll
~/dev/llparse/.venv/bin/python scripts/generate_loop_recurrence_expectations.py --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/recurrence_descriptions
```

The generated loop-description fixture/manifest records Python source hashes,
input hashes and the reference revision. The Python reference lowers scalar GEPs
before description; native byte GEP description covers those fixture addresses
directly. Non-integral pointer conversions remain opaque: equating distinct
casts would violate LLVM semantics (Python PY-009). Existing transformation algorithms and their output coverage are unchanged.


## Product normalization

`multiply` scales by constants, flattens nested products and preserves nonconstant
sums as factors. Addition/linear construction extracts common atomic factors,
including `x + x*y` and `x*y + x*z`. Truncated wider terms stay wrapped in forms
of the right width. Product factor ordering uses the shared context ranks and
complexity categories. Rank comparisons do not deliberately reproduce Python's
unused subproduct allocations (PY-010); reference comparisons check canonical
factor grouping and coefficients, with diagnostic factor ordering normalized.

Per-loop multiplication accepts at most one modeled progressing operand, and
its other factor must have no loop-local variant terms. Products of two counters
and counters multiplied by a varying load remain opaque. Products inside an
otherwise zero-step expression retain variant terms, which the strict describe
query filters. This supplies runtime-invariant scales and symbolic product
strides without claiming quadratic recurrences or general solver completion.


## Unsigned quotients and contiguous masks

`unsigned_divide` and `logical_shift_right` use the source width's unsigned
interpretation, retaining a Quotient term for a nonconstant numerator. Divisors
and shift counts are integer bit patterns at that width. Division by zero and
out-of-range shifts return None; divide-by-one and zero shifts reuse the form.
The numerator's width is retained when the quotient result is later truncated.
Constants fold using unsigned arithmetic, including negative signed encodings.

`mask_contiguous` accepts one run of set bits and represents it as an unsigned
quotient, truncation, zero extension and scaling. Zero/all-ones masks fold or
reuse the operand; other mask shapes return None. The explicit extension shape
is retained when masking a symbolic form causes its narrow coefficients to
cancel, matching the reference's grouping without claiming a new constant fold.

Loop description opens these instructions only for fully modeled invariant
numerators and constant IR right operands. Noncontiguous masks, varying divisors,
invalid shifts/division and quotients of a progressing counter remain opaque.
Term walkers preserve scope/variant checks through quotient numerators, and
products rank quotient factors between sums and opaque values. Independent native
tests cover all 8-bit numerators/divisors, mask/shift boundaries, 257-bit values,
wide divisors, interning, retained widths and foreign-context rejection.


## Integer min/max

MinMaxKind distinguishes signed/unsigned minimum/maximum. The shared algebra
folds constants with the appropriate comparison, removes duplicates and flattens
same-kind operands only at the same width. Truncated wider maxima remain explicit
terms: flattening across that boundary loses semantics (Python PY-011).

Loop descriptions recognize the four scalar integer intrinsics with matching
names, prototypes and argument widths, plus ordered integer compare/select
idioms with either branch order. Both inputs must be fully modeled invariants;
progressing inputs and local opaque terms remain unsupported. Unrelated calls,
malformed intrinsic signatures and unrelated selects stay opaque.

Independent tests exhaust all 8-bit operand pairs for each of the four kinds.
The ordinary Python inventory includes min/max descriptions, checked in both
query orders; the intentional truncation difference has separate regressions.
These analysis additions are not yet connected to transformation execution.


## Enclosing-loop recurrences

A Recurrence term holds a native loop header, start and step. Construction checks
natural-loop membership, expression ownership, widths, function scope and that
both forms are invariant in that loop. Zero steps collapse to the start.
Canonical sums combine recurrences of the same loop, cancel zero strides and
fold constants/invariant terms into starts. In a nested sum the innermost
recurrence takes in the enclosing ones; unrelated recurrences remain separate.
Truncation applies to both start and step. Multiplication distributes into a
recurrence only when the other factor is invariant in its loop; nonlinear
products retain grouped recurrence factors.

Per-loop analysis prepares enclosing header PHIs outside-in without recursive
analysis calls. An outer counter becomes a zero-step invariant in a nested loop,
while retaining its own loop identity, progression and separate pointer base.
Unproved widening of a progressing or truncated recurrence retains an extension
of the original narrow SSA value. Range/no-wrap proofs for distributing such
extensions remain to be ported.

The nested-loop fixture covers scalar and pointer counters through three loop
levels, same-loop cancellation, symbolic strides, products, truncation, unsigned
quotients and min/max. The reference inventory now contains 381 descriptions,
checked in both query orders and through the live diagnostic. Independent native
arithmetic checks use separate iteration counts, widths 1–257, unrelated loops
and local factors. This remains analysis groundwork; general pass execution and
its output parity numbers are unchanged.


## Range proofs and entry guards

ValueRange is an inclusive mathematical interval in a requested signed/unsigned
interpretation. RecurrenceExpressions::value_range queries the shared algebra;
LoopRecurrences::value_range adds entry guards and proven maximum backedge counts.
None means that a nonwrapping interval was not established. Expression DAGs are
walked iteratively, including long extension chains. Native instruction bounds
cover masks, shifts, quotients, extensions, or and bounded PHI input unions.
Products, min/max and enclosing recurrences combine operand bounds at their
recorded widths. This is deliberately not a complete LLVM known-bits analysis;
range metadata/attributes are not yet used as additional bounds.

entry_guards follows up to 32 single-predecessor blocks before the unique loop
entry, translating ordered/equality comparisons, branch direction and constant
add offsets into unsigned intervals. PHI inputs from prior iterations do not
inherit entry guards. max_backedge_count examines header/latch exit tests with
fully modeled constant-step counters and invariant bounds. The exit test must
dominate every backedge source, and the actual final counter, including possible
overshoot, must fit. Python misses these conditions (PY-012/PY-013); the native
regressions remain separate from ordinary parity expectations.

The new recurrence_ranges diagnostic and pinned generator expose guards, counts,
start ranges and full modeled-counter ranges. There are 625 reference
observations: 624 exact matches plus one explicit native precision improvement.
For the guarded masked sign extension, native analysis retains the guard-refined
expression and proves [0, 96] in both interpretations. Python conservatively
reports signed [-128, 120] and no unsigned bound. The manifest records both, and
an exhaustive input check validates the native result; this is not a Python bug.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example recurrence_ranges
~/dev/llparse/.venv/bin/python scripts/generate_recurrence_range_expectations.py --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/recurrence_ranges
```

These range APIs now also support widened counter/flag-aware descriptions.
Bootstrap count preparation and proof-enabled descriptions use separate cache
phases, preventing provisional unavailable proofs from becoming final results.
Transformation execution remains unchanged.


## Widened reads and no-wrap arithmetic

`describe_extended` and `describe_extended_any` read a scalar integer at an
explicit signed/unsigned wider width. The strict form filters opaque local
values; the any form retains an exact whole-value extension when no proof is
available. Equal widths reuse the ordinary description; narrowing/invalid widths
are errors, and pointer/vector extension requests decline.

Ordinary sext/zext instructions now use the same iterative query engine. Query
identity includes loop header, SSA value, signedness and width; provisional PHIs
of different reads cannot alias. Enclosing-loop queries run on the same event
stack, replacing ancestor-wide eager preparation. PHI-dependent intermediates
are not cached before their PHI resolves. A separate bootstrap phase computes
safe count facts without recursively requesting those same range proofs.

NSW and NUW permit distributing the corresponding extension through add, sub,
mul and shl, including symbolic invariant products and header-PHI updates. Nested
sext/sext, zext/zext and sext/zext casts collapse where their integer semantics
permit it. Bounded counters widen without flags only if the start/step span fits
the narrow interpretation. Signed-boundary crossings and unproved unsigned
negative strides remain opaque; NUW subtraction can prove a decrement directly.
Enclosing recurrences widen their starts and signed steps only with the required
range proof. Truncations remain barriers. Escaping PHIs retain their exit value
rather than pulling an opaque loop-local operand past the exit.

Direct extended-query expectations preserve 690 original Python observations.
618 match exactly; 72 have separately recorded invariant refinements, derived
without Rust output by extending a strictly invariant ordinary description in
Python's algebra after its range query succeeds. The primary reference TSV is
unchanged by this policy; a companion refinement TSV and manifest hash record
every alternative. These are conservative reference differences, not Python
correctness bugs. Tests check both query orders, strict/any behavior and the
ordinary invariance precondition. Independent bitvector checks cover flagged
symbolic arithmetic, bounded loops and signed boundaries; reference cases also
cover truncations and cast chains. 8,192-instruction flagged updates stay iterative.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example recurrence_descriptions
~/dev/llparse/.venv/bin/python scripts/generate_loop_recurrence_expectations.py --extended --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/recurrence_descriptions
```

Shifted PHIs are now supported as described below. Further known-nonnegative
normalization remains; interesting-use collection is now available as described
below. Post-increment classification is also available; fixup grouping follows
register/immediate operations and target offset legality.
The general formula/cost/expansion solver is still unported, and this analysis
is not yet connected to transformation execution.


## Shifted PHIs

A PHI with one backedge may take another independently modeled counter's value
one iteration late. If its entry expression is s and the update is
{s + d,+,d}, its description is {s,+,d}. The native helper checks invariant entry
terms, identical pointer bases, a nonzero modeled update step and the modular
start/step identity. Checks through the complete expression DAG reject opaque
local values, including provisional PHIs hidden in compound terms. The helper
runs only after the ordinary self-update test fails.

This supports symbolic strides, wrapping integers, pointer offsets, lag chains
and compatible wider reads on the same iterative evaluator. Multiple backedge
occurrences, mismatched starts, differing pointer bases, zero-step source
counters and mutually dependent PHIs decline this fallback, matching Python's
supported cases. A 2,048-PHI chain is tested with its final lag queried first.
Independent simultaneous-PHI simulations cover integer wrapping, pointer offsets
and defined NSW/NUW widened prefixes.

Range-based widening applies to progressing in-loop reads. An escaping SSA value
whose narrow description still carries a recurrence retains an opaque extended
exit value; it must not be assigned the body counter's progression. The bounded
shifted-loop fixture exercises this boundary for casts and explicit API reads.
No new Python correctness defect was found in these cases.


## Interesting counter users

`llvm_analysis::iv_users::collect_counter_uses` follows header PHIs through
interesting integer/pointer recurrences. The collector accepts scalar integers
of widths 8/16/32/64 and pointers, matching the reference's legal-width filter.
It retains describe_any expressions with unmodeled local terms when they still
have a modeled nonzero step. Unsupported/zero-step users terminate that path;
escaping PHIs are recorded directly, and already processed PHIs stop cycles.
An explicit event stack preserves Python's depth-first record order while
supporting deep use chains. LoopRecurrences exposes immutable module/function/
loop-info views for native consumers.

CounterUse contains the native user, source ValueId, every matching OperandId in
instruction order, the source expression and an initially false post_increment
flag. Records group one user/source pair, preserving repeated call arguments or
a store using the same pointer as both its value and address. These exact slots
will support role-specific fixups. Metadata/debug users are omitted. User order
is reverse function layout rather than operand insertion order; explicit
uselistorder permutations do not affect it.

CounterUses also returns entered instructions, including rejected terminals.
Escaping PHIs are recorded without being entered. The seeded variant validates
function ownership and commits processed-set changes only on success. Results
are snapshots; expression terms belong to the supplied recurrence arena and
operand links require revalidation after graph edits.

The diagnostic runs scalar-GEP preparation before collection. Pinned Python
expectations cover 80 uses and processed sets for 42 loops (122 observations),
all matching exactly. Tests include both loop orders, repeated operand roles,
debug metadata wrappers, variant expression terms, seed/cycle/error behavior,
explicit use-list reordering and an 8,192-instruction side chain. Python's
collector hits its recursion limit even after all descriptions are warmed
(PY-014). The diagnostic expression renderer is shared with recurrence_descriptions.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example iv_users
~/dev/llparse/.venv/bin/python scripts/generate_iv_user_expectations.py --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/iv_users
```

Address/basic/compare categories and post-increment decisions are now available
as described below. Target-aware normalized fixup groups, formula generation and
search follow. The general transformation still is not connected to this collector.


## Initial use classification and post-increment reads

`lsr_uses::classify_counter_uses` consumes collected snapshots and returns owned
ClassifiedCounterUse records. It validates function/arena scope, scalar widths,
source types and the complete set of repeated source slots before classifying.
The input records and IR remain unchanged. Existing post marks are preserved.

Uses inside the loop stay pre-increment. An outside use can read a post-increment
value when the latch dominates its block, or when a PHI's matching incoming
edges are all dominated by the latch. A noncanonical loop without one latch
gets no inferred post mark; unreachable dominance lookups decline. Normalization
subtracts the step from the start, retaining the original expression in the
counter-use snapshot. These are initial decisions before exit-condition moving
or shadow-counter preparation.

Each exact operand slot has a typed UseKind, optional memory access Type and
fully_outside_loop flag. Load/store/atomicrmw/cmpxchg address slots carry their
actual accessed type. The value slot of a store remains Basic even if the same
pointer is also its address. EQ/NE comparisons with an independently invariant
bound use bound minus normalized counter as IcmpZero when pointer bases cancel
or the operands are integers. Pointer comparisons retain their native layout
width. Self-comparisons and incompatible pointer bases remain Basic. Special is
reserved for later candidate generation. PHI placement uses each predecessor
edge, allowing one group to retain both inside and outside occurrences.

The classification inventory covers 80 uses across 42 loops (122 observations).
Post flags, expressions and placement follow the actual Python helpers; two
explicit slot-role refinements preserve store-value roles that Python's pair
classification treats as addresses. The manifest records those differences.
Native tests check both loop orders, independent modular comparison/post-read
execution, mixed PHI edges, all four memory instruction families, 32-bit pointer
layout, retained marks, invalid snapshots and unreachable users (Python PY-015).

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example iv_users
~/dev/llparse/.venv/bin/python scripts/generate_iv_user_expectations.py --classify --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/iv_users
```

Target-aware offset extraction and grouping are now available as described
below. Exit preparation and the general formula/search/expansion solver remain
unported; this classification does not yet rewrite the graph.


## Target-aware initial fixup groups

`lsr_registers` provides checked native register arithmetic, pointer-base
cancellation, symbol extraction and iterative immediate extraction through
recurrence starts. Constants wider than 64 bits retain the high remainder when
an i64 immediate is extracted (Python PY-016). Register decomposition and exact division are now available as described below;
any-extension operations are now available as described below.

`lsr_policy` supplies typed target hooks and the reference x86 small/PIC address
legality rules, signed32 immediates and feature flags. Cost fields and ordering
are provisional reference scaffolding; detailed cost modeling is a TODO, deferred
by agreement until more of the x86 backend is modeled.

`lsr_fixups::group_fixups` groups classified exact operand occurrences by
expression and kind, extracts only foldable immediates and reconciles offset
ranges. Mixed address access types become unspecified; incompatible spans split
groups. It retains precise OperandIds, post-increment reads and PHI placement,
checks source snapshots and loop/arena ownership, and leaves the IR untouched.

The pinned inventory has 74 groups, 95 exact-slot fixups and 43 loop processed
sets (212 observations), generated with the actual Python `_get_use` and
`_reconcile_new_offset` helpers. Documented slot-role refinements preserve stored
pointer values as Basic. These are initial groups before exit preparation,
formula generation or search, not parity with the full reference `plan()`.
Tests compare both loop orders and independently reconstruct modular address
reads; boundary checks cover x86 scales, symbols, offset ranges and overflow.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example iv_users
~/dev/llparse/.venv/bin/python scripts/generate_iv_user_expectations.py --groups --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/iv_users
```

## When to move on to the x86 backend

Prioritize a usable general rewrite path: basic formula construction/selection,
native expansion, remaining exit preparation and end-to-end corpus comparisons.
Keep cost heuristics minimal while doing that. The handoff point is when general
recurrences are being rewritten correctly, remaining corpus failures are understood,
and the largest limitations concern target instruction selection or target costs.
At that point, completing the x86 backend should take priority over tuning LSR.
The analysis/grouping APIs are now connected to the general transformation.
Before declaring the handoff, classify the remaining final-pass differences in
the broader 486-function sample. Some differences are already
known to be stronger dead-code removal or equivalent phases; they are retained
in the raw mismatch counts. Backprop now matches Python's 36-counter count under
the default search budget after the admissible-bound fix below. Do not tune
detailed target costs merely to reproduce Python's choices: those costs remain deferred as agreed.


## Register decomposition and exact division

`Registers::subexpressions` returns additive parts in the reference complexity
order. It separates a progressing register's start from its zero-start recurrence,
and can split enclosing recurrence starts up to the reference's three-level
limit. Separately stored pointer bases survive even when splitting stops. Typed
`from_base`, `sum`, zero/constant predicates and enclosing-recurrence queries
share the existing arena, scope and target-width checks.

`Registers::exact_divide` performs signed coefficient divisibility, including
starts and steps of enclosing recurrences. It uses an explicit work stack and
memoizes expression-DAG results. Zero divisors and nonmultiples decline; pointer
registers decline except for the identity divisor. This operation does not claim
to model an LLVM sdiv instruction or to compute a modular inverse.

Pinned observations now cover 474 source descriptions across eleven fixtures:
4,639 predicate, ordered decomposition and division results, all matching the
actual Python register methods. Native tests compare both loop orders and check
that summing the parts, or multiplying an accepted quotient by its divisor,
reconstructs the original expression. Independent concrete execution covers
wrapping counters, nested pointer strides, retained bases at the depth limit,
32-bit pointers/address spaces and signed/wide coefficients. No additional Python
bug was found in this chunk.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example lsr_registers
~/dev/llparse/.venv/bin/python scripts/generate_lsr_register_expectations.py --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/lsr_registers
```

Native Formula construction/canonicalization and legality are now available as
described below; candidate generation and expansion remain. Any-extension and its range-based normalization helper are now available. Costs remain provisional. These register APIs
are not yet wired to a general rewrite, so the final-pass parity numbers above
remain unchanged.


## Typed formulas and initial matching

`lsr_formula::Formula` represents global/base/unfolded offsets, base registers
and an optional scaled register. A NonZeroI64 scale is paired with its register,
so a scale without an operand cannot be constructed. Base-register presence is
derived from the operand list. Canonicalization preserves repeated registers,
moves a recurrence into a unit-scaled slot when appropriate, and supports the
reference unscale and last-element deletion operations. Register counts retain
multiplicity for later candidate uniquing.

`initial_formula` partitions each expression into modeled progression/invariant
terms and opaque loop-local terms, including local pointer bases. The resulting
one/two-register formula is canonical. Formula target foldability checks the
whole group's offset interval and the unit-scale base-sum fallback. A separate
reconstruction helper combines typed register arithmetic without editing IR,
validates context/scope and declines incompatible pointer scales/combinations.
Target foldability is not itself proof that the expander can place a computation.

The pinned diagnostic contains 77 initial formulas, 98 exact-slot fixups and
44 loop processed sets (380 observations including formula register operands).
It uses actual Python initial matching, canonicalization and legal_use helpers,
with the already documented stored-pointer slot refinements. Both loop orders
match. Tests also reconstruct each group's expression, check canonicalization
idempotence and operand multiplicity, exercise local pointer bases, signed offset
endpoints/overflow and the unit-scale fallback, and reject foreign expressions
and incompatible widths. The additional local-base fixture passes LLVM 21.1.8
verification. No new Python correctness defect was established.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example iv_users
~/dev/llparse/.venv/bin/python scripts/generate_iv_user_expectations.py --formulas --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/iv_users
```

Five local candidate stages are now available as described below; remaining
generators, selection and native expansion are still unported. Formula and
register operations are analysis APIs; the general transformation
still does not execute them. Remaining exit preparation is still open. Cost tuning stays deferred, and this is not yet the x86 backend handoff
point described above.


## Local reuse candidates

`lsr_candidates::CandidateInputs` collects ordered stride ratios, negated
EQ/NE factors and multiple interesting widths from validated counter snapshots.
`CandidatePlan` seeds initial formulas and generates these local reuse stages:
reassociation, invariant combination, symbolic offsets, constant offsets and
exact stride scales, followed by widening reuse as described below. Reassociation follows the reference's bounded depth and
complexity increment. Outside Basic groups may become Special for a negated
register. Insertion requires a canonical, target-legal formula; per-use dense
register IDs key an order-independent multiset that retains repeated registers.

The staged plan preserves the original fixup groups, exact operand slots and
analysis arena. Symbol extraction uncovered a concrete reconstruction requirement:
a pointer register with its base removed contributes a byte offset alongside an
explicit symbol, without materializing a null pointer. Formula reconstruction now
handles this case in both base and unit-scaled slots. Moving constants/offsets in
registers wider than 64 bits preserves high bits instead of truncating them to a
target immediate. These APIs still do not edit LLVM instructions.

Actual Python helpers generate the inputs and each of these five stages. The
pinned inventory now has 101 groups/123 fixups across 50 loops, 959 final
formulas and 6,535 observations, including 632 ordered register-use entries. Existing documented
store-slot refinements remain explicit. Both loop orders match. Every generated
formula is canonical, legal and unique by register multiset. Same-width formulas
reconstruct the original expression; widened formulas preserve its low bits,
checked with independent modular evaluation. Independent concrete tests execute every candidate for the scaled-address
fixture across wrapping inputs; additional tests cover local/external
symbols, outside negations, wide high constants, stage order/completion, stale
slots and foreign contexts. The new fixture passes LLVM 21.1.8 verification.
No additional Python correctness bug was established.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example iv_users
~/dev/llparse/.venv/bin/python scripts/generate_iv_user_expectations.py --candidates --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/iv_users
```

This comparison invokes individual reference generator stages on initial
classified groups with no chain registers; it is not a comparison with the full
Python plan(). Compare rescaling still needs no-wrap proofs. Widening and
cross-use constant offsets are now implemented below. Selection and native expansion,
remaining exit preparation and chains/invariant fixups also remain. Detailed
cost tuning stays deferred. General transformation execution and final-pass
parity have not changed, so the backend handoff criterion is not yet met.


## Any-extension and widening reuse

`Registers::any_extend` chooses an integer register whose truncation recovers the
source register. It does not promise a particular sign/zero interpretation of
its high bits. Constants retain their signed representative, truncated opaque
values can recover their original width, compatible extensions retain their
signedness, and enclosing recurrence starts/steps extend using an explicit DAG
work stack. Single-term arithmetic uses the reference range-based normalization;
other sums remain whole extensions. Pointers decline. Integer truncation is also
available as a checked register operation.

`LoopRecurrences::value_range_without_guards` retains proven enclosing counts
without adding a particular use's entry guards. This is the range context used
for reusable extension normalization. Borrowed recurrence contexts now expose
term widths, just as owned ExpressionData already did.

The register inventory contains 1,467 queries over 489 source descriptions.
1,464 match Python exactly; three separately recorded alternatives fold an
extension of zero to zero using Python's own algebra, without Rust output. The
raw reference table remains intact. Independent modular evaluation verifies low
bits for all supported queries in both loop orders, alongside all 8-bit input values with selected wide inputs, width/ownership errors, equal start/step roots, guard independence
and an 8,192-node extension DAG. These representation differences are not a new
Python correctness bug.

Widening candidates require target-free truncation and a register already used
by another group. Register-use tracking includes candidates accepted by earlier
groups during this stage. Explicit chain-only reuse is deferred with chain
preparation. Formula reconstruction truncates wider integer registers to the
use's width and continues to reject pointer-width changes and narrower inputs.
The staged Python comparison now includes the actual _generate_truncates helper;
the widening-stage observations match. Tests cover positive shared counters, unshared
counters and a policy that denies free truncation. Both new fixtures pass LLVM
21.1.8 verification.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_protocol_target cargo build --example lsr_extensions
~/dev/llparse/.venv/bin/python scripts/generate_lsr_register_expectations.py --extend --check --rust-binary ../llparse_rusty_protocol_target/debug/examples/lsr_extensions
```

Remaining work includes compare rescaling, selection/native
expansion and remaining exit/chain/invariant preparation. Detailed costs remain
deferred. These are analysis/candidate APIs; the general pass still does not
execute them, so final-pass parity and the backend handoff status are unchanged.


## Cross-use constant offsets and ordered register uses

`RegisterUses` records first-seen register order and sorted use indices. Every
accepted formula updates this one tracker, which now serves widening and
cross-use reuse. CandidatePlan exposes immutable uses, header, inputs and tracker
accessors so callers cannot invalidate its indexes by editing those lists.

The cross-use stage groups registers by their expression without an immediate,
then considers the first, last and nearest-above-midpoint offsets in signed order.
It moves differences into foldable base offsets or explicit add offsets, including
scaled-register compensation and the reference constant-cancellation filters.
Midpoints use i128 to round toward zero without i64 overflow. Narrow uses retain
reference i64 wrapping; uses wider than 64 bits decline offset moves that would
lose high bits. The work list is formed before candidate insertion, preserving
the reference's ordering and deduplication.

The comparison now invokes actual _generate_cross_use_constant_offsets and
includes the final ordered Python register-use tracker. All 6,535 observations
match, including 632 tracker entries and 959 final candidates across 101 groups
and 50 loops. Both loop orders are checked. Every tracker membership is also
recomputed independently from accepted formulas. Tests demonstrate folded scaled
addresses, explicit add offsets that share an existing counter, and reuse across
MIN/MAX signed64 boundaries with concrete wrapping execution. A separate BigInt
oracle checks midpoint endpoints; the added fixture passes LLVM 21.1.8 verification.
No additional Python correctness bug was established.

These candidates still need selection and native expansion. Compare rescaling
and remaining exit/chain/invariant preparation also remain. Detailed costs stay
deferred; transformation execution/final-pass parity and the backend handoff
status are unchanged.

## Native instruction emission

`lsr_expand::InstructionEmitter` now emits typed LLVM instructions through the
module's native editors. It supports wrapping scalar arithmetic and literal
folding, six-instruction local reuse of plain operations, operand-availability
bounded hoisting, casts, byte GEPs, all four integer min/max kinds, and real
counter PHIs with linked start/backedge operands. Pre/post increment reads reuse
available updates or emit a local update. Canonical-loop and dominance checks
reject update points that cannot supply the latch. Possibly-zero unsigned
division stays at its requested placement rather than being speculated outward.

The emitter exclusively borrows the module and owns a CFG/loop/dominance snapshot;
its operations change instructions, not CFG edges. Failed operations erase all
new instructions together, including cyclic PHI/update pairs, and remove their
counter-cache entries. Interned constants may remain. Native dominance queries
also expose availability immediately before an instruction with no operands.
Invoke edges and mandatory EH-pad placement are respected. Pointer conversions
use data-layout pointer widths; byte GEP offsets retain their own integer width
so LLVM applies the address space's index-width semantics. Nonintegral-pointer
casts are declined.

`lsr_emit` is explicitly a smoke-fixture diagnostic, not a general transformation
driver. Its generated arithmetic and local-step counters pass module verification,
parse/print stability and LLVM 21.1.8 verification. Tests cover rollback/recovery,
constant wrapping/poison, placement, pointer layouts, and exhaustive 8-bit min/max
semantics. The local SSA-step fixture exercises emission, not new affine analysis.

The full expression-DAG scheduler and existing-counter matching still need to
connect this kernel to candidate formulas. Formula selection/fixup application,
compare rescaling and remaining exit/chain/invariant preparation are also pending.
General pass execution and historical final-pass parity are unchanged. Detailed
cost modeling remains deferred; this is not yet the x86-backend handoff point.

## Native expression-DAG scheduling

`lsr_expand::ExpressionExpander` consumes scalar Expression roots from an owned
ExpressionData snapshot and returns native ValueIds. Both projection and emission
use iterative work stacks over a private flat DAG. Native arena terms remain
shared: values, nested recurrences, min/max, quotients, products, whole-form
extensions and low-bit truncations all have lowering paths. Negative summands
become subtraction; powers of two become shifts. Sums place pointer bases first,
order terms by loop depth and group same-depth offsets into byte GEPs. Invariant
pointer bases can become the start of an enclosing pointer recurrence.

Each expansion includes its post-increment header set and requested increment
positions in the cache context. Update positions are checked even for invariant
roots. Counter starts and steps must be invariant in their own loop; a changing
coefficient is rejected rather than accumulated as a changing PHI update.
New counters share the emitter's cache. A failed root rolls back every
new instruction it created, including completed child counters, while preserving
previous successful roots. The module remains exclusively borrowed throughout;
source uses are replaced separately with native operand editors.

The high-level affine model continues to decline pointer arithmetic when pointer
and index widths differ. Identity reads, nulls and explicit integer/pointer casts
retain their normal semantics; the primitive byte-GEP emitter still accepts
mixed widths. Nonintegral pointer bases can participate in GEPs but are not
converted to integers. This avoids silently interpreting a pointer-width sum as
index-width arithmetic.

The new `lsr_expand` diagnostic expands one named value at a function's single
return and replaces that exact operand. It demonstrates the complete native
analysis-to-emission path, without formula selection:

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target cargo build --example lsr_expand
../llparse_rusty_target/debug/examples/lsr_expand tests/fixtures/lsr_expand_dag.ll nested inner answer
```

Tests materialize all 312 strict descriptions across the candidate fixtures after
loop preparation and verify every resulting module with LLVM 21.1.8. An 8,192-node
quotient DAG exercises iterative construction, expansion and destruction. LLVM
execution compares 320 expanded scalar/pointer/nested-loop calls against their
original functions, plus 64 post-increment calls against modular arithmetic.
The separate compare_lsr_expansion.py script invokes the actual pinned Python
Expander and the Rust diagnostic: all 320 Python and 320 native results match the
original loops. This is execution equivalence on those inputs, not output-shape
or final-pass parity. The script checks the reference revision before running:

```sh
~/dev/llparse/.venv/bin/python scripts/compare_lsr_expansion.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_expand --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

Existing-PHI matching/reuse is still pending. The general pipeline still needs
formula selection and fixup application, compare rescaling and remaining
exit/chain/invariant preparation. Detailed costs remain deferred. The expression
API now emits real IR, but it is not yet wired into general strength reduction;
the historical final-pass parity and x86-backend handoff status are unchanged.

## Existing-PHI reuse and expansion inputs

`ExpansionInputs::capture(analysis)` now consumes the finished LoopRecurrences
analysis, retaining both its ExpressionData and original-counter descriptions.
This keeps roots and reuse candidates in the same arena and ordering, with no
second analysis context or textual matching. `ExpressionExpander::new` takes
this snapshot. Hand-built algebra can use ExpansionInputs::from_data, which has
no source-PHI inventory. Captured function identity is checked before use; the
source graph must remain unchanged between capture and construction.

Counter matching prefers the first equivalent header PHI in source order. A
candidate must have a canonical preheader/latch and a plain first-operand chain
of at most eight adds, subs or byte GEPs, with steps available in the preheader.
A pre-increment read returns the original PHI without emitting instructions. A
post-increment read uses the entire existing backedge update when available;
otherwise it expands the full step and computes one local add/GEP. Requested
increment positions apply to new counters, not an existing counter's update.

Reuse must not reintroduce poison promises discarded by modular description.
The native IR's poison-flag/metadata queries check the described dependency
slice, along with typed call-site/declaration parameter and return attributes.
Opaque leaves stop that traversal because their exact SSA values are already
inputs of the requested expression. Debug/annotation metadata and harmless
function attributes remain eligible. Source flags and uses are not weakened or
changed. PY-017 records the confirmed Python helper difference. Reuse is also
declined when a start/step counter is read post-increment: that changes the new
counter's initialization. PY-018 records the Python helper's missing check and an
LLVM execution witness (native 4144, Python 4128).

The reuse comparison checks 17 cases against the actual pinned Python expander:
twelve match, and five intentionally decline computations that could introduce
poison. The native integration suite also covers raw inbounds updates, full-chain
post reads, early post reads, first-PHI preference, snapshot ownership and rollback
of completed new child counters while retaining reused counters. The original
312-description inventory, 8,192-node DAG and execution comparisons still pass.
An additional 64 nested-loop executions check that outer post-increment reads
change the inner start correctly, for both pre/post reads of the inner counter.

```sh
~/dev/llparse/.venv/bin/python scripts/compare_lsr_phi_reuse.py --python-root ~/dev/llparse_reference_25e56113 --rust-binary ../llparse_rusty_target/debug/examples/lsr_expand --opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

General formula selection and fixup application are next. Compare rescaling and
remaining exit/chain/invariant preparation still remain. Cost tuning is deferred;
the general driver and final-pass parity have not changed, so this is not yet the
x86-backend handoff point.

## Selected-formula application

`ApplicationPlan::prepare` checks a caller-selected list of groups/formulas
against the live analysis and target legality. It retains exact source operand
slots, comparison partners, PHI incoming insertion points and computation widths.
`ExpressionExpander::apply` consumes the expansion session, materializes each
register independently (retaining selected sharing), then replaces all selected
slots together through `Module::set_operands_and_verify`. No snapshot survives
that mutation for further expansion.

The new module editor runs the full verifier inside the existing operand-update
transaction. Failed dominance, PHI or operand-contract checks restore the exact
operand links and reverse-use order before returning. Application also rolls
back all instructions it materialized if a later fixup or final commit fails,
including completed counter cycles. Interned constants/debug formatting hints
may remain, as in the primitive emitter; source operands are restored.

Application handles basic/address/special uses, repeated operand roles,
post-increment fixups, original PHI incoming slots, folded/unfolded offsets,
explicit symbols, scaled registers, widening with final truncation and Eq/Ne
comparisons against zero. Pointer comparisons can change both operand types to
integers in one verified update. Explicit symbols use integer byte-offset
registers rather than manufacturing null-based pointer counters. Negative-scaled
compare offsets follow the actual modular equation; PY-019 records a confirmed
Python sign error in this helper case.

`lsr_apply` runs GEP/loop preparation, native use classification, grouping and all
currently ported candidate stages, then applies caller-selected formula indices
and native dead-code cleanup. Defaults select candidate zero per use. This is a
solution-application diagnostic, **not** a cost solver or a replacement for the
default x86 pipeline:

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target cargo build --example lsr_apply
../llparse_rusty_target/debug/examples/lsr_apply tests/fixtures/lsr_apply.ll phi_edges loop
# Optional trailing USE:FORMULA pairs select other candidates explicitly.
```

The application tests execute 690 checks with LLVM: 320 original/transformed
loop comparisons, 240 pointer-compare/PHI-edge checks, 64 explicit-symbol loads,
64 widening checks across i8 wrap, and two negative-scaled compare inputs. They
also check independent stored-pointer roles and rollback both before and at
operand commit. The verified module editor has separate dominance/PHI rollback
and related-type-update tests.

Still pending: automatic formula selection (with provisional costs), connection
to the general driver, compare rescaling and remaining exit/chain/invariant
preparation. This application layer makes no CFG edits; critical-edge scheduling
and invoke/callbr result availability need their separate edge-preparation stage.
Eq/Ne comparisons carrying samesign are currently declined before mutation.
Detailed cost tuning remains deferred. Broad final-pass parity and the backend
handoff status have not yet changed.

## Automatic selection with provisional costs

`llvm_analysis::lsr_selection::select_formulas` now searches the generated
candidates in reference order, including shared-register reuse pruning and the
first-root visited-register rule. Search/backtracking uses an explicit stack;
8,192-use solutions do not require recursive frames. Costs count shared
registers once, counter updates, local additions and nonfolded scales. Detailed
setup, spill and x86 instruction costs remain TODOs as agreed.

The default budget is 100,000 candidate attempts. A budget stop returns a whole
solution (the best completed solution, or initial formulas if none completed)
and explicitly reports `LimitReached`. Exhausting the reference reuse heuristic
can return no solution; this is not a proof of global optimality. Selection does
not mutate the source graph.

The frozen oracle calls the actual pinned Python `_solve` with the same
provisional cost callback over the recorded Python candidate inventory. All 50
loops match in choices and costs. This establishes search parity for that
inventory, **not** parity with Python's full target cost model.

`apply_lsr_solution_in_loop` connects generation, selection, verified application
and DCE for a prepared loop. The diagnostic also performs GEP/loop preparation:

```sh
../llparse_rusty_target/debug/examples/lsr_apply tests/fixtures/lsr_expand_dag.ll affine loop --auto
~/dev/llparse/.venv/bin/python scripts/generate_lsr_selection_expectations.py --check --rust-binary ../llparse_rusty_target/debug/examples/lsr_select
```

The new driver is opt-in. Its automatic rewrites pass 384 LLVM execution checks,
including a useful register-sharing choice and the zero-budget fallback.
Remaining work: default-pipeline integration, exit/chain/invariant preparation,
critical/EH edge scheduling and broad corpus validation.
Samesign compares remain declined. The backend handoff point has not been met.


## Zero-preserving compare rescaling

Normal `CandidatePlan` generation now includes `CompareScale` between constant
and ordinary scale generation. It scales every register and both offsets,
adjusting the folded offset for the original fixup. The complete reconstructed
comparison, including its fixup offset, must pass `scale_for_zero_compare`.
Individual register products are insufficient to prove their sum safe.

Odd factors preserve zero modulo 2^bits without range assumptions. Even factors
require a mathematical interval for the original expression whose product fits
the signed width. `LoopRecurrences::expression_range` includes enclosing-loop
ranges, entry guards and the requested number of extra iterations. Compare
rescaling requests one extra iteration for post-increment fixups. Arithmetic on
range endpoints stays arbitrary precision; only the emitted expression is
modular. Pointer/symbolic comparisons, widths above 64, differing fixup offsets
and unproved ranges decline. Flag-only proofs for even scales remain an
optimization opportunity; the reference helper's proof is not copied blindly.

PY-020 records an actual Python candidate-generation/rewrite bug: scaling the
i8 recurrence `{0,+,64}` by 4 collapses it to zero. Native generation declines
that even scale. New tests exercise signed boundaries, all i8 bit patterns for
odd scales, wide constants, sums, offset ranges and every new bounded Eq/Ne
candidate through LLVM verification/execution (432 inputs).

The existing seven-stage candidate and solver oracles retain their original
inputs. `GenerationOptions { compare_scales: false }` and the diagnostics'
`--no-compare-scales` flag explicitly replay that inventory; normal generation
and the opt-in automatic driver include the new stage. The replay still matches
6,535 actual Python observations and 50 actual `_solve` results with provisional
costs. These are scoped oracle checks, not eight-stage or final-pass parity.


## Fixed-reference oracle refresh

All current oracle manifests are regenerated from Python `af583f58`. Algebra,
recurrence/range/register queries, use classification, grouping, seven-stage
candidates and provisional solver choices have unchanged expected values.
Live native diagnostics still match them, with the previously documented slot,
constant-extension and precision refinements. Original/native/Python expansion
comparisons pass all 640 LLVM executions on the fixed reference.

The 16 native-pass snapshots also use the fixed Python revision. Six
scaled-address outputs now drop counter `nuw`/`nsw` flags during general PHI
reuse (PY-017). Rust's pattern rewrite preserves those source flags because it
does not introduce counter uses. Its fixture comparison asserts both versions'
exact flags before normalizing that one update; other IR still compares exactly.
This is an explicit poison refinement, not byte-for-byte final-pass parity.

The candidate/solver inventory still excludes the additional CompareScale stage;
that stage has separate native zero-equivalence and LLVM execution coverage.
Default-driver integration, remaining preparation and broader final-pass parity
are still pending.


## Default pipeline integration

`x86_strength_reduce` and its explicit-layout variant now use the general native
pipeline. `run_lsr_pipeline` accepts a policy and `SelectionOptions`. Existing
countdown/address subpasses run before formula analysis; each analysis is rebuilt
from the resulting graph. Formula materialization does not run DCE until the
pipeline has disposed of its temporary LCSSA handles. The standalone application
API keeps its existing materialize-and-DCE behavior.

Per-loop reports carry `formula_solution` (selection status, indices, cost,
work examined and graph-edit counts). A budget stop remains `LimitReached` with
a complete solution. Unsupported preparation stays explicit. Typed
`StrengthReduceError::Solution` propagates application errors; earlier verified
preparation remains, and transactional application restores its own source slots
on failure. Samesign compare promises are still declined rather than dropped.

Pattern-specific structural/golden tests call `run_lsr_stages`. Default entry
points have separate layout, ownership, error/report and execution coverage.
The general driver performs 384 new LLVM execution comparisons (320 scalar/
pointer/nested cases plus 64 memory-load/sharing/budget checks). It also succeeds
and LLVM-verifies on all 46 functions in the 50-loop pinned corpus.

The updated Python unit-source probe excludes fragments inside f-strings and joined line lists instead
of misreporting them as Rust parser failures. With local names ignored, the
23 complete current inputs yield 3 exact matches and 20 output mismatches,
with no Rust or Python failures. These differences still need intermediate-stage
comparison; provisional costs and missing preparation prevent a parity claim.
Remaining work includes exit/chain/invariant preparation, critical/EH edges,
flag-only even-scale proofs and broad LLVM/benchmark corpus validation. Detailed
x86 costs remain deferred. The backend handoff point is still pending.


## Rotated exit tests and counter update placement

`prepare_lsr_exit_conditions` now implements the placement/post-read portion of
Python's `OptimizeLoopTermCond`. When the latch exits, eligible exit tests are
marked as post-increment reads. An earlier exiting block must dominate the latch
and must not have a potentially shared counter use requiring its pre-increment
value. Exact stride ratios, signed width normalization and target-legal address
scales implement that reuse check. Nonrotated loops retain a latch-terminator
update anchor without marking their header exit tests.

Integer comparisons move next to their branches when singly used. Shared
comparisons are cloned with typed properties/metadata retained; the original's
other users remain linked. Use counts are checked as edits progress, allowing a
comparison shared by two exits to be cloned for one and moved for the other.
Non-compare conditions (such as truncations) can also be marked without moving
or cloning them. The earliest dominating condition determines the anchor for
new counter updates. Maximum/select-bound simplification is still separate.

The full pipeline rebuilds recurrence/use analysis after these edits, normalizes
the marked reads, and passes the anchor through `ApplicationPlan` into expansion.
Custom anchors must be non-PHI loop instructions dominating the latch. Per-loop
`exit_preparation` reports retain the preparation facts; they are snapshots,
not a promise their instruction handles survive later DCE. `changed()` records
moves/clones, not analysis-only markings. Preparation and application failures
retain distinct typed causes, with earlier verified phase edits preserved.

Native preparation decisions match the actual fixed Python helper on ten loops
(after Python's normal GEP preparation). Source revision and the committed
candidate manifest's input hashes are checked:

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target cargo build --example lsr_exit_conditions
~/dev/llparse/.venv/bin/python scripts/compare_lsr_exit_conditions.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_exit_conditions
```

New full-pipeline executions cover 160 scalar/pointer/early-exit cases and every
i8 bit pattern for a truncation-controlled branch (256 more checks). The full
pinned inventory still LLVM-verifies in all 46 functions. The 23 Python unit
sources now give 7 exact matches and 16 differing outputs, with no failures.
Chains, shadow IVs, exit-value/invariant preparation, critical/EH
edges and remaining cleanup still need work. Detailed costs remain deferred;
this does not establish full strength-reduction parity or the backend handoff.

### Poison-safe post reads

Normalized post reads may contain `start-step` even when their actual first
value is independent of a possibly poison stride. Expansion canonicalizes
`start+step` in a private, resumable algebra fork before emitting a new counter;
its PHI then represents the actual current read. Term IDs/order are retained,
new private terms never escape, and repeated shifts are cached. Other loops'
post-read options and custom increment anchors remain in the cache key.
Existing SSA increments can still be reused when shifting retains all initial
terms. If it cancels an initial term, expansion uses the shifted form instead.
Source PHI initial values and updates are checked separately for dependencies
lost by canonicalization, with the source PHI a boundary only for its update.

Regressions include simple/factored strides, unused equivalent PHIs whose
initial values are poison, and a full-pass noundef exit call with a poison
stride. The actual fixed Python full pass still introduces poison on that
case; see PY-021 and `scripts/reproduce_python_poison_stride.py`. This deliberate
correctness difference is separate from structural output parity.

## Maximum-bound preparation

`simplify_lsr_maximum_bounds` recovers relational exit tests hidden by a select
maximum: `{1,+,1} == smax(1,n)` becomes `>= n`, and `!=` becomes `< n` (unsigned
forms use unsigned predicates). Both comparison operand orders, all ordered
select predicates and commuted select-condition operands are supported.
`1+smax(0,n)` becomes `> n` / `<= n` when its n+1 arm has nsw or native range
facts exclude signed overflow. A wrapping offset bound is deliberately declined.

The test must dominate the unique latch and exit on equality; its bound must be
loop invariant. These conditions prove that defined executions reach the target
before wrap. Merely recognizing modular `{1,+,1}` does not establish that proof.
Source metadata/debug users remain linked; rewrites preserve the original
comparison result and operand-slot identities, dropping samesign and unknown
metadata while retaining dbg/annotation. Maximum selects with only debug uses
remain until normal DCE salvages them. The default exit-preparation API runs
this helper first, rebuilds analysis, and records its edits in `maximum_bounds`.

Seventeen ordinary cases match actual fixed Python OptimizeMax predicates and
operands. Six additional native positive cases cover signed offsets and
commuted equality. Regressions execute 6,908 defined inputs against their
original functions after standalone preparation and again after the full pass
(13,816 comparisons). The same runs include declined reversed-edge, bypassable,
changing-bound and wrapping-offset cases. i2/i64/i257 graph/print/LLVM checks,
metadata/identity preservation, debug salvage and invalid-header checks cover
the native API boundaries.

```sh
~/dev/llparse/.venv/bin/python scripts/compare_lsr_maximum_bounds.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_exit_conditions
```

Fixed Python main still rewrites a maximum when equality continues the loop;
the actual full pass changes an i8 function's result from 1 to -64. PY-022
records the LLVM-verified/executed reproducer. The native implementation declines
that shape. Shadow IVs, chains, exit-value/invariant handling and critical/EH
edge preparation remain; costs are still provisional and backend handoff is
pending.

## Floating shadow induction variables

`reduce_shadow_induction_in_loop` now replaces eligible sitofp/uitofp header-PHI
reads with exact floating PHIs and fadd/fsub updates, one per loop invocation.
It uses native numeric constants, stable values, precise incoming edges and
verified operand replacement. Source widths fit the target format precision;
actual backedge bounds and either nonwrapping ranges or widened flag proofs
establish the integer progression. Positive constant add/sub steps and commuted
addition are covered. Negative add steps, reverse subtraction, nonconstant
starts and casts of nonheader PHIs remain outside this preparation rule.

The target policy explicitly opts into supported scalar types; x86 currently
allows float/double/x87. Strict-FP attributes, including grouped attributes,
prevent this transformation. New instructions have no fast math promises.
Debug uses remain linked to the shadow through their original operand slots.
Repeated invocations use distinct handles even when debug names coincide.

The default pipeline records `shadow_induction` and typed shadow errors before
running countdown/address/exit/formula stages. Standalone casts outside a loop
are supported when their source is the header PHI. After pipeline LCSSA repair,
an exit-PHI source no longer satisfies that rule; it is deliberately left for
future exit-value handling. Generic policies default to no legal shadow types.

Live comparison with fixed Python preparation agrees on 15/17 cases, including
exact initial/step encodings. Native range proofs additionally permit the
unsigned decrement; native preparation declines strict-FP functions that the
Python helper currently accepts. These are documented decision differences,
not new claimed Python miscompilation reproductions.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target cargo build --example lsr_shadow_iv
~/dev/llparse/.venv/bin/python scripts/compare_lsr_shadow_iv.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_shadow_iv
```

Regressions execute 104 defined float/double input pairs after standalone
preparation and another 104 after the full pipeline. Source executions with
nsw/nuw overflow are excluded; unflagged wrapping cases must retain the cast.
x87's 2^64-8 initial value receives an exact-bit assertion and native/LLVM
verification, rather than a host JIT execution claim. The ARM macOS JIT cannot
compile x87 operations, so execution modules exclude extended-format functions.
All 46 pinned functions still LLVM-verify. Python unit-source comparison remains
7 exact / 16 structurally different, without failures. Detailed costs remain
deferred. Chains, exit-value/invariant handling, critical/EH edge preparation
and broader parity remain before a backend handoff.

## Exit-value rewriting for otherwise unused induction pairs

`rewrite_lsr_exit_values` reconstructs the live exit-PHI reads of an affine
counter whose ordinary live users are only its update/PHI and those exits.
For an observed unit-stride equality exit, the backedge-count residue is
`(bound-start)*step`, modulo that counter's width. Substituting it into a
same-width target recurrence is valid even after wraps; no absolute trip-count
or no-wrap claim is needed. Pointer bases must agree for pointer comparisons,
and non-integral pointer controllers/results are declined.

The phase handles current and updated values, negative unit control strides,
commuted equality/addition, multiple exit PHIs, multiple exiting edges into one
exit block, outside predecessors, and byte-pointer offsets. Every needed edge
of one counter pair must be provable and fit the small expansion budget before
that group is accepted. Missing preheaders/latches, multiple exit blocks,
nonunit equality strides, differing widths and live loop-body uses are declined.
Cost is the existing small expansion-budget heuristic; detailed x86 ranking
remains deferred.

The native expander materializes invariant expressions and all selected operand
replacements commit in one verified transaction. Exit PHI/result/operand and
CFG identities remain stable. The caller owns ordinary DCE; the default driver
runs the phase after formula application and before temporary LCSSA cleanup.
A shared read-only DCE liveness walk ignores pure dead arithmetic users without
prematurely deleting cleanup handles. Debug operands stay linked until normal
DCE salvages removed counters. Typed exit-value errors and per-loop reports
remain available through the public driver.

The live Python comparison agrees on edge expressions in 13/16 cases after
Python's required GEP preparation. Native additionally handles commuted
updates, dead arithmetic users and grouped current/update exit PHIs. No new
Python miscompilation is claimed for these extra optimization opportunities.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target cargo build --example lsr_exit_values
~/dev/llparse/.venv/bin/python scripts/compare_lsr_exit_values.py --rust-binary ../llparse_rusty_target/debug/examples/lsr_exit_values
```

Tests perform 6,672 original/native execution comparisons across standalone and
full-pipeline runs, plus 16 store/LCSSA pipeline cases that assert the unused
counter is actually eliminated. They cover wrapping i8 counters, both induction
phases, multiple edges/PHIs, bypassed entry with a poison unused bound, pointer
controllers/results, nonunit/width/live-use declines, grouped all-or-none
behavior, i257 output, non-integral pointers, invalid headers and debug salvage.
All 46 pinned functions still LLVM-verify. The 23 Python inline sources remain
7 exact matches / 16 structural differences. The exit-value unit example now
eliminates its unused counter; its remaining output difference is equality
operand order. This does not establish full strength-reduction parity.

Remaining work includes chains, invariant handling/tested-value reuse,
congruent-PHI/increment cleanup, critical/EH edge preparation and broader parity.
Detailed costs remain provisional. Backend handoff remains pending.


## Automatic PHI edge preparation

`prepare_lsr_phi_edges` prepares native operand slots before expansion snapshots
are captured. It splits supported non-header critical edges and result-producing
invoke/callbr normal edges, including single-input destination PHIs. Each original
PHI value/label slot and result retains its identity. Shared fixups prepare an
occurrence once, while parallel occurrences remain separate. Header backedges
are retained by the critical-edge rule. Critical invoke unwind edges into
landingpads are split through split_landingpad_predecessors, preserving existing
PHI slots and the original exception result. All predecessors of a selected pad
are split together. Owned destination plans group shared requests before edits;
ordinary normal-edge slots remain valid when preparation is interleaved. Windows
funclet and indirect destinations remain for specialized handling.

The automatic solution driver first selects formulas, prepares their needed
edges, then rebuilds recurrence analysis, candidate generation and selection.
No expression from the old arena survives CFG mutation. Low-level application
callers still invoke preparation before creating their own analysis/plan.
`LsrSolutionReport::prepared_edges` records CFG edits, including when a new
selection declines after preparation. Initial no-use/no-solution outcomes do
not prepare edges. Each edge split is transactional; earlier verified splits
remain if a later transformation errors.

This covers ordinary critical-edge scheduling, normal-edge availability and
critical landingpad inputs. Tests execute both standalone and default-pipeline
solutions with actual C++ throws, under normal and zero-budget selection, and
also materialize a caller-selected widened formula after a copied landingpad.
Loop preparation also handles landingpads shared with outside-loop invokes:
each unwind predecessor gets its own pad, creating dedicated exits for the loop.
The original exception result and PHI operands retain their identities. Tests
exercise subsequent LCSSA/cleanup, pattern stages and both selection budgets,
including throws before loop entry and from either loop invoke. Initial
unsupported preparation still declines before any edits. Normal invoke and
callbr default predecessor groups now feed pure branch preheaders, merged
latches or dedicated ordinary exits. The IR and pass share the same native
successor-slot capability query; no opcode strings or printed syntax are used.
Tests execute a live invoke result through a newly prepared loop preheader,
normal/exception paths, mixed normal/parallel predecessor groups and callbr
fallthrough. Windows funclet preparation, indirect handling, IV chains and
broader final-pass parity remain unfinished. Detailed costs stay deferred.


## IV-chain candidate discovery

The first native stage of the chain port is `lsr_chains::collect_chain_uses`.
It walks processed terminal counter users on the header-to-latch dominator path,
then offers header-PHI latch inputs. It preserves exact repeated operand slots
and looks through exactly one truncation. Typed records and recurrence expressions
refer directly to the native graph; there is no textual representation.

The `lsr_chain_uses` inspector and `scripts/compare_lsr_chain_uses.py` compare this
walk against the actual pinned Python `_collect_chains` routine with its chain
construction hook instrumented to record accepted inputs. All fourteen fixture
loops and 69 candidate operands match, including pointer byte GEPs after Python's
required lowering. This does not test grouping or profitable-chain selection.

`collect_chains` now groups candidates using base identity, operand types and
invariant increments, tracks near/far users and implements the reference's simple
register-count heuristic. It captures profitable sources and retains rejected
chains for inspection. The eight-chain cap applies before filtering. Grouping
uses native term/value identities; the expression fallback is boxed so simple
base keys stay small.

The inspector's `--groups` mode and `compare_lsr_chain_groups.py` compare the
actual Python construction and profitability walk, including rejected chains.
All 33 chains, 65 links, constant deltas, near/far user sets, heuristic decisions
and three captured sources match. Symbolic deltas are tagged in this comparison;
these are not generation or execution-equivalence results. Native tests also
check invariant deltas, repeatability, foreign expression arenas and graph
preservation.

Standalone chain expansion is implemented through `ChainExpansionPlan` and
`ExpressionExpander::apply_chains`. It supports prior-base selection, deferred
offsets, pointer arithmetic and narrow consumers, committing exact slots in one
verified transaction. Native execution tests compare integer, pointer, symbolic,
wrapping and narrow cases. Definedness checks conservatively reject poison or
undef dependencies not justified by the original computation (see PY-026).
This is not a claim of full Python generation parity: additional congruent-PHI
tail normalization is left to the separately checked cleanup.

The automatic solver and default pipeline now reserve non-head chain slots
from ordinary and invariant fixups. Interesting widths/factors still come from
all counter uses. Retained source registers have zero marginal register cost
and are eligible widening reuse inputs. `apply_with_chains` emits both stages
against the unchanged source graph and commits their disjoint slots together.
Definedness declines roll back and rebuild the complete ordinary solution;
reports expose applied and declined chain counts. Symbolic cross-width deltas
without a proven extension also fall back to ordinary solving.

Integrated execution tests cover normal and zero search budgets, and the pinned
46-function corpus still transforms and LLVM-verifies. The broader Python inline
comparison remains seven exact matches and sixteen structural differences out
of 23, with no failures. Next: investigate those differences and broaden final
pipeline comparison; additional congruent-PHI normalization and unsupported
control-flow preparation remain optimization/coverage gaps.
Detailed target costs remain deferred; full strength-reduction parity remains
incomplete.

## Reuse original counter operands at their own fixups

General expansion deliberately excludes counters with stronger poison promises.
Application can still retain a header PHI or its direct Add/Sub/byte-GEP update
at the exact operand slot that already reads it. The prepared native description
must match the selected whole register, including type and post-increment phase,
and the source must be available at the insertion point. This does not add the
flagged counter to general reuse or preserve arbitrary expensive expressions.

This removes a redundant shifted counter from the Python scaled-address example
under normal search. Zero-budget initial formulas can still choose a separate
countdown. Both budgets execute correctly across 36 original/native memory
comparisons; own-slot flagged integer and inbounds-pointer reuse is also checked.
The pinned 46-function corpus LLVM-verifies. Exact Python comparison remains
seven matches and sixteen differences: in the scaled-address case the remaining
difference is only the order of equality operands.

## Unreachable counter operands

`poison_unreachable_counter_uses` replaces counter inputs that cannot execute
with same-typed poison, following Python's unreachable-use handling. It checks
individual PHI incoming edges as well as whole dead blocks, preserving live
inputs which happen to read the same SSA value. It also handles repeated inputs
and dead CFG cycles. Collection and the single verified operand transaction use
native value/slot identities; no source instruction or CFG node is removed.

Automatic loop application and the default pipeline run this preparation before
rebuilding formula analyses. `poisoned_unreachable_slots` records the edits even
when the solver subsequently has no uses or no solution. Such edits trigger DCE
and pipeline change reporting; the standalone helper leaves cleanup to callers.
The no-use loop with only dead consumers now loses its unused counter cycle.

Tests cover exact slot/result preservation, live/dead mixed PHI inputs, repeated
pointer operands, unreachable cycles, invalid/foreign headers and idempotence.
Both automatic application and the default pipeline execute correctly under
normal/zero budgets across 48 original/native comparisons. The pinned 46-function
corpus still LLVM-verifies. Exact comparison remains seven matches and sixteen
differences; the Python unreachable-use example now differs only in equivalent
counter phase and PHI input order, with both outputs using poison in dead inputs.

## Share newly emitted pre/post counters

Ordinary post-increment expansion now reads the update of the same base
recurrence used by pre-increment readers. Previously it unconditionally emitted
a shifted recurrence, which could leave two PHIs for one selected register.
The Python narrow-compare example now has one wide counter, matching Python;
its remaining differences are PHI input and equality operand order. The shadow
counter example now differs only in PHI input order.

Two cases retain shifted expansion: cancellation must not carry a poison stride
into a defined first read, and an already available shifted source counter can
avoid allocating another PHI. The latter keeps the scaled-sum example at one
counter; its phase still differs equivalently from Python's result.

Tests check both pre/post query orders without source candidates, wrapping
symbolic strides, existing shifted-counter reuse, and cancelled poison strides.
Execution checks cover 64 modular pre/post reads, the shifted source loop, and
64 original/native narrow-compare array sums. The 46-function corpus still
LLVM-verifies. Raw final-output comparison remains 7 exact/16 differences/0
failures; phase sharing with other existing counters still needs investigation.

## Prefer selected shared counters over redundant source phases

Formula application establishes ordinary reads before post-increment reads.
An emitted-counter cache keys by recurrence and expansion options, excluding
only that counter's own read phase. It retains outer-loop phase and requested
increment-placement distinctions, and does not depend on the moving first
insertion anchor. Own-slot source reuse yields to an already emitted selected
counter; cancellation still takes the definedness-safe shifted path.

The loop-without-preheader example now shares one counter between call argument
and exit test, removing the old counter cycle. Its output differs from Python
only in PHI input order. A regression checks the two remaining header PHIs
(selected counter and running sum) and 40 original/native executions, including
the loop-skipping branch. All 59 related tests and the 46-function LLVM verifier
replay pass. Raw comparison is now 6 exact/17 differences/0 failures: the former
exit-test-without-maximum match differs only in independent instruction order
after the application-order change. No formula or arithmetic was added there.

## Do not retain delayed PHIs as cheap source counters

Own-slot reuse now requires a header PHI to update itself through a bounded
Add/Sub/byte-GEP chain (at most eight arithmetic instructions). A backedge
through a different PHI is a delayed counter and does not qualify. Retaining
such a source could keep multiple counter cycles live despite selecting only
one register. Flagged genuine counters remain eligible at their exact slots;
general source reuse still requires its independent definedness proof.

The scalar delayed example now uses one counter instead of two, and the bounded
example one instead of three. Both retain equivalent phase differences from
Python. The multiple-backedge example now matches Python exactly. Execution
regressions cover 128 wrapping original/native comparisons under normal and
zero search budgets, plus the bounded narrow post-compare result. Poison lags
which recover a defined value remain opaque and pass their execution checks.
All 46 final corpus outputs LLVM-verify; comparison is 14 exact, 4 further
operand-order-only, 28 remaining differences, zero failures.

## Enclosing loops with conditional entry predecessors

Counter expansion/reuse accepts a unique outside predecessor even when that
block also branches around the loop. The selected inner loop is prepared, but
enclosing loops may lack a dedicated single-edge preheader. Requiring such a
preheader for the enclosing counter caused failures in the gnugo findsaver and
Rodinia backprop benchmark functions where Python completes.

Placement now records the unique entry predecessor separately from the
hoistable preheader. Counter starts use the former with the existing availability
and definedness checks; general invariant hoisting continues to require the
latter. No enclosing CFG edge needs splitting. Reuse capture and congruence
checks use the same entry distinction.

A reduced nested sum fails on the previous commit in a fresh isolated build.
It now passes 128 original/native executions across flagged/plain outer updates,
normal/zero search budgets and the loop-skipping path, checking closed-form
expected sums and unchanged block identities. The 86 related tests include
emission, expansion, formula/chain application, poison recovery, invariant
hoisting and unwind preparation. Both previously failing benchmark functions
and the complete 151-case replay now transform and LLVM-verify.

## Share constant offsets of enclosing counters

Expansion now indexes enclosing counter terms by header, type, pointer base,
exact initial-value terms and exact stride. Terms that differ only in their
initial modular constant can read an available counter plus an integer/byte-GEP
offset. Sources are either independently proven reusable original counters or
plain counters emitted in the same expansion session. Increment phase, enclosing
phase options and requested increment positions remain part of availability.
Start/step cancellation still takes the existing definedness-safe path.

This shares incidental enclosing terms without changing the solver's selected
current-loop registers or target costs. Indexing uses native term/value identity
and deterministic source order; rollback discards newly created handles. The
rollback regression now changes the stride as well as the initial constant so
it continues to require a new counter rather than taking the new offset reuse.

The 151-function benchmark replay shows these scalar integer/pointer PHI counts:

| Function | Python | Rust before | Rust after |
| --- | ---: | ---: | ---: |
| spectral-norm eval_A_times_u | 5 | 9 | 5 |
| CoMD timestep | 24 | 26 | 24 |
| bisect dbisect | 23 | 25 | 24 |
| backprop bpnn_train_kernel | 36 | 56 | 54 |
| netbench internet_checksum | 13 | 14 | 14 |

Equal totals do not imply identical register choices or measured runtime parity.
The raw comparison remains 98 exact, 6 further operand-order-only and 47 other
differences, with no failures; all 151 Rust outputs LLVM-verify.

Kernel regressions cover 256 execution checks of integer/pointer offsets,
wrapping values, both phases, and captured/new counters. A poison-dependent
initial value remains separate from a defined one. The kernel test fails on the
previous commit in a fresh isolated build (four PHIs instead of one). A reduced
adjacent-product pipeline test checks one emitted parent counter and 64 original/
native executions under normal/zero search budgets. All 74 related tests pass.

The real spectral function also passes 2,048 bitwise output comparisons with
the original (1,024 Python and 1,024 Rust) over 16 trip counts, including the
nonpositive bypass and unrolled/remainder paths. The host-neutral execution
extraction removes target-tuning string attributes and metadata; executable
instructions, ordinary attributes and arithmetic flags are retained.

## Share proven defined symbolic initial offsets

The enclosing-counter index now also accepts different invariant initial terms.
It computes their difference in the native recurrence algebra and shares only
when the resulting offset is guaranteed defined and stable. Opaque leaves use
the existing chain definedness proof: `noundef` arguments, frozen values and safe
plain dependencies qualify; arbitrary potentially undef/poison arguments do not.
Division and shifts must also have safe constant operands. Constant differences
remain eligible even when their common initial terms are not guaranteed defined.

Offset DAGs run through the iterative scheduler, retaining phase, placement and
rollback rules. This avoids moving an unfrozen argument from the once-selected
PHI initial value to repeated reads that could choose different undef values.
Pointer sources retain exact base identity and address space.

Backprop now has 40 scalar integer/pointer PHIs, down from 54 after constant-only
sharing and 56 before it; Python has 36. The remaining four are still an open
optimization difference. The kernel regression covers integer and pointer
offsets, pre/post phases and unfrozen/`noundef`/frozen leaves: 384 concrete
execution checks, plus structural rejection of unsafe sharing. It fails before
this extension with two PHIs instead of one for a defined symbolic offset.
All 75 related tests pass, as do the 151-output LLVM verifier replay and pinned
comparisons. Raw comparison counts remain unchanged; no full-parity claim follows.

## Constant-operation proofs for chain strides

Chain dependency checks now understand scalar constant-count shifts and unsigned
constant division with safe counts/divisors. Replacement operations still need
plain properties; unsafe counts, exact/wrap promises and unfrozen arguments do
not become guaranteed defined. A power-of-two stride pipeline regression passes
64 original/transformed executions under full and zero search budgets.

The 151-case comparison remains 98 exact/six operand-order-only/47 other
differences, with all outputs LLVM-verified. Backprop remains at 40 counters
versus Python's 36; two chains still decline because their flagged head adds a
poison dependency absent from later original operands. This is unfinished.

## Chain heads already consumed by memory accesses

The guard now recognizes stable chain heads dereferenced before the replacement
in the same or a dominating block. Poison there already makes the original
execution undefined; reusing the head's strict dependencies cannot introduce
that poison on a previously defined execution. Potentially undef heads remain
ineligible, and storing a pointer as data, freezing it before dereference,
late accesses and sibling-path accesses provide no such proof. Delta
requirements and source arithmetic flags are unchanged.

Backprop's two declined chains are now retained, reducing its scalar counter
count from 40 to 38 versus Python's 36. The later unrolled inner loops still
choose different formulas/initial phases. The reduced regression passes 32
original/native/expected execution checks; 127 related tests pass. The full
151-case comparison remains 98 exact/six operand-order-only/47 other differences,
with every raw Rust output LLVM-verified. Full parity is still unproven.

### Remaining backprop counters are sensitive to the search cap

The default 100,000-state searches for the two affected unrolled inner loops
report LimitReached. With an unchanged cost model and a diagnostic-only
1,000,000-state budget, both complete after 308,279 states and emit 36 scalar
counters, matching Python's count; LLVM verifies the result. Default behavior
remains unchanged. Investigate search efficiency separately from the deferred
detailed x86 cost model. Equal counter counts do not establish final-pass parity.

## Broader benchmark replay (300 files)

An evenly spaced sample of 300 files up to 100,000 bytes, selecting up to two
functions per file, completes 486 cases: 327 exact matches, 17 further
operand-order-only differences and 142 other differences. There are no failures
or unsupported inputs. All 486 raw Rust outputs and all 486 Python outputs pass
LLVM verification. Artifacts are in /tmp/llparse-lsr-broader-300-01.

A long-running gnugo/suicide case eventually completes. A process sample locates
repeated work in recurrence descriptions inside PHI traversal; current analysis
avoids caching while PHIs are active. Investigate scoped provisional caching
without reintroducing cycle/query-order bugs. The remaining mismatches still
need classification; verifier success alone does not establish equivalence.

## Scoped caching of provisional recurrence descriptions

Descriptions made while PHIs are active now share a temporary cache. Each PHI
invalidates descriptions computed inside its scope on resolution, retaining
only its completed description in the enclosing scope. A shared 48-level DAG
regression verifies affine results and subsequent reads in both query orders.
All 158 related tests pass. gnugo/suicide drops from over 85 seconds to 0.566
seconds locally; all 486 broader corpus Rust outputs remain byte-identical.
This improves analysis performance without changing comparison counts.

## Admissible bounds improve capped formula selection

Remaining-use cost bounds distribute a register's unchanged provisional cost
among every use that might reference it. Componentwise minima cannot charge a
register more than once across a completion. Conservative fixed-point rounding
and integer final costs preserve a lower bound. Prune only branches that cannot
improve the current complete solution; keep formula order, visited-register
rules and the 100,000-state default. Negative costs disable this extra bound.

Backprop now emits 36 scalar counters under the default budget, matching Python.
The affected searches still report LimitReached. A captured solver regression
finds the completed-search solution within the default cap; exhaustive small
completion checks cover shared/repeated registers and all cost components.
All 110 related tests pass. Four other broader-corpus functions lose one scalar
counter each. Costs remain provisional, and instruction counts can increase.

Both broad replays complete without failures and all emitted IR LLVM-verifies.
Raw comparison counts remain 327/17/142 across 486 cases and 98/6/47 across 151
(exact/operand-order-only/other differences). Counter improvements have not
established full parity; classify the remaining output differences next.

## Inline difference classification and executions

All nine inline cases beyond operand order now have individual explanations in
[strength_reduction_differences.md](strength_reduction_differences.md). They are
counter phases/origins, pure instruction placement, dead-code removal and one
extra address calculation. The execution checker passes 1,107 original/Python/
Rust calls over 369 scenarios and rejects three LLVM-valid negative controls.
It checks returns, callback hashes, written memory and untouched sentinels.
Raw comparison counts remain unchanged. These bounded executions supplement
the documented algebra; they do not prove general equivalence or classify the
remaining 142 broader-corpus differences.

## Preserve PHI-edge planning context across automatic splitting

The driver now remembers which forwarding blocks came from in-loop edges.
Replanning retains that original profitability context instead of promoting
Basic uses to Special solely because their new forwarding block lies outside
the natural loop. Actual CFG analyses and placement are recomputed as before;
preexisting outside-loop uses retain their normal Special-formula eligibility.

A reduced ten-exit regression checks 456 original/native/expected results across
standalone/full pipeline and normal/zero budgets. Its normal-budget header drops
from ten counters to one; the pre-fix build fails it. All 148 related tests pass,
including unwind preparation. Compressor scalar PHIs drop 35 to 26, versus
Python's 27. Only that function changes in the 486-case replay, and every raw
output verifies. Raw comparison counts remain unchanged. See
[strength_reduction_differences.md](strength_reduction_differences.md) for the
mechanism, instruction-count tradeoff and remaining corpus work.

## Final congruence cleanup of affected enclosing headers

Inner expansion can create counters in ancestor loops. The general pipeline
now runs its existing safe congruence cleanup on strict ancestors of applied
inner solutions, outermost first, and then DCE. Fresh analyses and the existing
poison/phase guards remain mandatory. No-use inner loops do not trigger this
cleanup. Reports expose enclosing_congruent_ivs and enclosing_removed_instructions
separately from the innermost stage entries.

Nested regressions pass 178 original/native/expected comparisons under full and
zero budgets; all 144 related tests pass. Jacobi drops 49 to 40 scalar PHIs
(Python 44); three other broader-sample functions also lose duplicates. Both
486- and 151-case replays complete without failures and LLVM-verify every raw
output. Raw match counts remain unchanged. The remaining extra-PHI cases and
coverage limits are tracked in
[strength_reduction_differences.md](strength_reduction_differences.md).


## Share equivalent cast results across exit expansions

Plain inverse constant offsets now cancel modulo the integer width. Identical
plain casts share dominating native values, with deterministic candidate
selection and operand-available early placement for newly emitted casts.
Poison promises, EH placement and nonintegral pointer restrictions remain
conservative. Existing instructions are not moved or rewritten by the emitter.

bmha_init's two excess exit PHIs disappear (nine to seven, matching Python).
All 84 related tests pass, including 40 reduced original/native executions;
the previous commit fails the reduced cast-count regression. All 486 broader
and 151 original outputs LLVM-verify. Broader raw counts are now 326/16/144
(exact/order-only/other); original counts 98/5/48. The newly nonmatching outputs
are explained by pure cast placement or inverse-offset simplification in
[strength_reduction_differences.md](strength_reduction_differences.md).
All 1,107 inline execution calls and three negative controls still pass.
Fourteen broader cases retain extra scalar PHIs; full parity is unfinished.


## Include emitted constant shifts in safe counter congruence

The provenance guard accepts plain scalar Shl by a folded in-range constant,
using the existing chain-definedness predicate. Operand traversal and all
promise/opaque-dependency guards remain. This fixes a mismatch between the
emitter's power-of-two scaling and the reuse proof: emitted shifts previously
blocked removal of equivalent original promised counters.

pcmp drops five to four scalar PHIs, TC 13 to 12 and RTC 15 to 14, matching
Python. Jacobi drops 40 to 39 versus Python 44. All 111 related tests pass,
including 350 start/step and 48 reduced memory-loop execution comparisons.
Flagged/variable/out-of-range shifts remain rejected. All 486 broader raw
outputs LLVM-verify, with unchanged 326/16/144 raw counts and no pass failures.
Inline execution checks still pass all 1,107 calls and three negative controls.
Eleven broader functions retain extra scalar PHIs; full parity is unfinished.


## Execute the actual corpus checksum difference

Classified internet_checksum's extra scalar PHI as a counter two above the
original residual length, with an equivalent post-update exit expression.
The vector setup's i28 truncation is lossless for positive i32 lengths; both
versions use the same rounded-down vector bound. The extra counter remains
an optimization-quality gap; this classification does not remove it.

The new checksum execution script uses actual saved corpus functions and an
independent wrapping-sum oracle. All 2,070 original/Python/Rust calls over 690
scenarios pass, including scalar/vector boundaries, odd tails and negative
lengths; two LLVM-valid mutants are rejected. Source hashes and Python revision
are saved in its report. No new Python correctness bug was found. Full parity
and the remaining eleven extra-PHI cases are still unfinished.


## Avoid materializing shifts of already cheap source counters

Own-slot source retention now checks complete formulas including offsets,
not only their register component. Every selected consumer must be a cheap
read of the same native source PHI; other counters/expensive consumers and
already materialized registers retain normal sharing. This preserves source
promises and phase semantics while avoiding a duplicate counter solely for
re-expressing its original operand. Target costs/search settings are unchanged.

G_do_miller, TreeCCParse, internet_checksum and list_print_n now match Python's
scalar-PHI counts; sgesl also loses four counters. All 114 related tests pass,
including 288 new original/native/expected comparisons. The actual checksum
checker passes 2,070 calls and two negative controls; inline checks retain
1,107 calls and three controls. All 486 raw outputs LLVM-verify, without pass
failures. Raw counts become 326/15/145; alabel's new text difference is a
simpler equivalent pointer phase, documented in the differences file.
Seven broader cases retain extra scalar PHIs. Full parity remains unfinished;
selection cost reports still describe provisional selected formulas rather
than a detailed cost of the retained source instructions.


## Match increment values to equal-phase live PHIs

Congruence cleanup now matches a direct update against a safe already-live
header PHI in the same phase, when its original PHI has no other live ordinary
user. Fresh analyses, canonical poison provenance, integral address domains,
exact types, dominance and transactional operand verification remain required.
No arithmetic, motion, CFG edit or target cost change is added. Report these
replacements through merged_increments; ordinary DCE removes the obsolete IV.

Simulator main drops eight to seven scalar PHIs, matching Python. It is the only
changed function in a fresh 486-case replay; all raw outputs LLVM-verify and
raw counts remain 326/15/145. All 117 related tests pass, including 183 new
original/native/expected comparisons with callback hashes/counts and existing
lag/poison recovery guards. The checksum and inline execution checkers still
pass 2,070 and 1,107 calls respectively, including their negative controls.
Six broader functions retain extra scalar PHIs. Full parity remains unfinished.


### Guarded enclosing current-value sources

The expander now reuses stable enclosing counter sources consumed by a strictly
dominating branch, preserving the requested insertion point and current-value
phase. This removes nodeListPrettyPrint's remaining excess counter; broader
verification and limits are recorded in
[strength-reduction differences](strength_reduction_differences.md#guarded-enclosing-counter-reuse-2026-10-18).
Parity work is paused after this chunk while structure and iteration speed are
reviewed. Raw output mismatches remain unclassified; full parity is not claimed.
