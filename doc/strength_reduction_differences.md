# Strength-reduction output differences

Current groups and review status are in the [parity plan](strength_reduction_parity_plan.md)
and [case ledger](strength_reduction_cases.json). The dated sections below retain
their historical comparison counts.

Reference: Python `af583f584cd339bab94fe36ddfd19d3b73b85670`.
Native comparison: Rust `11787269`. Raw comparison counts remain unchanged.
This document records explanations and additional evidence; it does not redefine
nonidentical output as an exact match.

## Python inline tests

Of 23 cases, six match exactly and eight more differ only in PHI incoming-pair
or symmetric equality operand order. The remaining nine are explained below.
Their generated original/Python/Rust harnesses pass LLVM verification and 1,107
function calls across 369 input scenarios. All three versions are checked
against independent expectations where an observable result exists.

| Test (without `test_`) | Difference | Explanation |
| --- | --- | --- |
| `any_extend` | Dead setup and negated countdown | Rust uses `r = -d` modulo i32, advancing by +2 where Python advances `d` by -2. Both stop on zero. Python also retains unused setup arithmetic. |
| `chain_head_also_rewritten_as_an_ordinary_fixup` | Pointer origin and one extra address instruction | Python's pointer starts at allocation+48, Rust's at allocation+72; both advance by 120. Every store compensates for the 24-byte difference. Rust recomputes an address that Python reuses. |
| `compare_scales_need_the_scaled_sum_to_fit` | Counter phase and exit read | Python's PHI is Rust's PHI minus one modulo i8. Python's increment supplies Rust's current value; Python's second add supplies Rust's exit test. Both return -1. |
| `exit_test_without_maximum` | Independent instruction placement | The same pure sum update is placed before versus after the separate exit-result expression. SSA dependencies and the signed exit comparison agree. |
| `iv_users` | Dead load removal | Rust removes an unused ordinary nonvolatile load and its address. Callback arguments and the returned trip count agree. Equality operand order also differs. |
| `negated_scale_compare_with_both_offsets` | Negated equality counter | `start-42` and `42-start` have identical zero tests. The backedge is constant false. All 256 i8 inputs are checked. |
| `subexpressions_keep_nested_recurrences` | Dead arithmetic removal | Python retains unused products and a sum. They have no side effects or poison-consuming users. Both retain the fixed loop control and return void. |
| `unrolled_offsets_share_a_use` | Pointer origin | Python uses base+8 with offsets -8/-4/0; Rust uses base with offsets 0/4/8. The same three locations are written per four-element iteration. |
| `uses_in_unreachable_blocks_read_poison` | Counter phase and live exit read | Rust's PHI is Python's PHI plus one; Python returns its increment where Rust returns its current value. The unreachable incoming value is poison in both. |

### Execution coverage

- Countdowns: 16 positive even trip counts and five setup values, including a
  poison argument used only by dead arithmetic. Odd counts and enormous
  wrapping iteration counts are not executed.
- Linked list: check every field and padding byte in the 2,424-byte allocation,
  including all 60 written node labels/links and untouched nodes. A test-only
  malloc wrapper initializes fresh allocations with a sentinel. The checker
  uses the port's 64-bit pointer layout; it does not replace the pass's IR.
- Exit sum: signed minimum, negative values, zero, and positive counts through
  512, checked against `max(n,1)*(max(n,1)-1)/2`.
- Counter users: eight trip counts through 64, checking both return values and
  an ordered rolling hash of callback arguments. The retained Python loads use
  a valid initialized buffer; undefined executions through bad pointers are
  not used as test evidence.
- Nested dead arithmetic: five argument combinations, including integer
  boundaries and poison used solely by discarded arithmetic.
- Unrolled stores: five sizes through 64 elements; check all 256 buffer slots
  after each call, including sentinel slots that must remain untouched.
- Unreachable uses: both live exit branches, checking return values and absence
  of callback effects. The permanently looping input is not executed.

Three LLVM-valid negative controls must exit with failure: replace the i8
result with zero, discard a callback argument, and introduce a store into an
untouched slot. These checks ensure that the harnesses observe returned values,
callback effects and the write footprint.

```sh
python3 scripts/compare_strength_reduction_unit_sources.py \
  --ignore-local-names --classify-operand-order \
  --rust-binary ../llparse_rusty_target/debug/examples/x86_strength_reduce \
  --output-dir /tmp/inline-comparison
python3 scripts/check_lsr_inline_differences.py \
  --comparison-dir /tmp/inline-comparison \
  --output-dir /tmp/inline-execution \
  --llvm-opt /path/to/llvm-21/bin/opt
```

The comparison command exits with status 1 while textual differences remain;
its output directory still contains the complete comparison. Execution reports
include the Python revision and SHA-256 hashes of all three input versions.
The initial checked artifacts are `/tmp/llparse-lsr-inline-execution-03`.

## What remains

These nine explanations account for the small inline cases, including an
optimization difference in address reuse. They do not establish equivalence of
arbitrary inputs or classify the broader corpus. In the 486-function sample,
142 differences remain beyond the narrow operand-order category. Continue
checking those for extra counters, incomplete transformations, conservative
poison handling, and choices attributable to the deferred target cost model.

### Broader counter inventory and `compress` investigation

Among the 159 raw mismatches, 136 have equal scalar integer/pointer PHI counts,
18 have more in Rust, and five have fewer. The 17 operand-order-only cases are
in the equal-count group, leaving 119 equal-count cases among the other 142.
These counts include all scalar PHIs, not just induction variables; equal counts
do not classify the remaining instructions or prove equivalence.

The largest excess is FreeBench pcompress2 `compress`: Python 27 versus Rust 35.
All eight extra scalar PHIs occur in one unrolled inner-loop header: Python has
two there, Rust ten. This case is **not** a search-limit or declined-chain gap:
the relevant native searches complete and there are no declined chains.

The first native plan uses one shared step-nine recurrence. Applying it requests
critical PHI-edge preparation, after which the driver rebuilds analyses and
reselects. The new forwarding edge blocks are outside the natural loop. Uses
that were `Basic` before splitting now satisfy `all_fixups_outside_loop` and
are promoted to `Special` by scale generation. The second plan selects ten
recurrences rather than the first plan's one. Python plans before splitting
its edges and retains Basic uses with shared offsets.

A diagnostic-only run disabling Basic-to-Special promotion emits 26 total scalar
PHIs, with one in the affected header; LLVM verifies it. This isolates the
classification change but is not a proposed global removal of Special uses or
an execution proof of the altered full compressor. No production code was
changed by this experiment, and the diagnostic binary was rebuilt normally.

The subsequent fix preserves original PHI-edge planning context across automatic
edge preparation, as described below. Independently supplied outside-loop uses
remain eligible for Special formulas. Detailed target cost tuning remains
deferred. Relevant artifacts:

- `/tmp/llparse_lsr_remaining_counter_inventory.log`
- `/tmp/llparse_lsr_compress_loop_inventory.log`
- `/tmp/llparse_lsr_compress_formula_diagnostic.log`
- `/tmp/llparse_lsr_compress_python_plans.log`
- `/tmp/llparse_lsr_compress_no_special.{ll,log}`

### Preserve planning context across automatic PHI-edge splitting

The native driver now records forwarding blocks created from in-loop edges and
retains the original in-loop classification for their PHI operands when it
rebuilds the plan. This changes a profitability annotation only. Recurrence
analysis, dominance, placement and operand validation still use the updated CFG.
Provenance propagates across multiple forwarding blocks, including specialized
unwind preparation. The context is local to the current loop's materialization;
preexisting outside-loop blocks retain their normal classification.

A reduced nine-lane loop has ten possible exits. Previously, preparation made
ten phase counters attractive; the fixed normal-budget pass uses one. Tests
exercise standalone application and the full pipeline, under normal and zero
search budgets, checking 114 base/limit combinations in each mode against the
original and independently calculated results (456 comparisons). They cover
every exit and wrapping i32 index additions. A separate test confirms that
explicitly prepared outside-loop uses can still generate Special formulas.
The isolated pre-fix build fails the counter-count regression.

In `compress`, scalar PHIs drop from 35 to 26, versus Python's 27; the affected
header drops from ten to one, versus Python's two. Total instructions rise from
544 to 562 (Python 569). These counts do not establish runtime superiority or
whole-compressor execution equivalence. The reduced execution regression and
148 passing related tests, including unwind preparation, validate the changed
mechanism. All 486 broader raw outputs LLVM-verify; only `compress` changes in
that sample. Raw match counts remain 327 exact, 17 operand-order-only and 142
other differences. The nine inline execution checks still pass all 1,107 calls
and reject their three negative controls.

The broader inventory therefore has 17 functions with extra Rust scalar PHIs,
six with fewer, and 136 equal among the 159 raw mismatches. The largest remaining
excess is Jacobi (49 versus 44); its extra PHIs occur in two enclosing headers
and one inner loop. Further classification and targeted fixes remain open.

### Clean up counters in affected enclosing headers

Jacobi's remaining excess exposed a pipeline gap: expansion in an innermost
loop can create counters in enclosing loops, but congruence cleanup previously
visited only the innermost header. The existing phase/poison-safe cleanup finds
nine redundant ancestor PHIs in Jacobi when run separately.

The pipeline now cleans strict ancestors of loops with applied formula
solutions, in order from outermost to innermost, then runs ordinary DCE. No
new congruence rule or target cost is introduced. Fresh analyses describe each
header. `LsrPipelineReport.enclosing_congruent_ivs` records header/count pairs;
`enclosing_removed_instructions` reports final DCE separately from per-loop
solution DCE. Innermost report entries retain their original scope. An inner
loop with no counter uses does not trigger unrelated parent cleanup.

Two- and three-level regressions execute 178 original/native comparisons under
normal and zero search budgets, with independent expected sums. They cover
one and two affected ancestor headers, original flagged updates versus plain
representatives, zero-input do-while paths, and parent-before-child cleanup.
The pre-fix build leaves four PHIs in the two-level parent where at most three
are needed; the fixed regression also checks cleanup reporting. Existing nested
poison-recovery executions and nonintegral-pointer rejection tests still pass.
All 144 related tests and Clippy pass.

The broader replay removes 14 scalar PHIs across four functions:

| Function | Rust before | Rust after | Python |
| --- | ---: | ---: | ---: |
| fasta main | 30 | 28 | 30 |
| sgesl | 60 | 58 | 58 |
| Crystal_Cholesky | 60 | 59 | 65 |
| Jacobi | 49 | 40 | 44 |

All 486 raw outputs LLVM-verify. Raw comparison counts remain 327 exact,
17 operand-order-only and 142 other differences. In the separate 151-case
sample, fasta and deliver change; deliver drops from 22 to 21 PHIs (Python 24).
All 151 outputs verify and raw counts remain 98/6/47. The pinned and inline
comparisons are unchanged; all 1,107 inline execution calls and three negative
controls still pass. These checks do not establish whole-program execution
parity for all corpus functions or runtime performance parity.

Among the 159 broader raw mismatches, 15 now have more scalar PHIs in Rust,
eight fewer and 136 equal. The largest remaining excesses are two PHIs each in
G_do_miller, bmha_init and genG__align11. Scalar counts remain triage evidence,
not a classification of all remaining output differences. Artifacts:

- `/tmp/llparse_lsr_parent_cleanup_inventory.log`
- `/tmp/llparse-lsr-parent-cleanup-bench-01/report.json`
- `/tmp/llparse_lsr_parent_cleanup_verify.log`
- `/tmp/llparse_lsr_parent_cleanup_before.log`


## Cancel inverse offsets and share dominating casts

The two extra scalar PHIs in bmha_init were exit merges, rather than extra
loop counters. Expansion separately computed `trunc(iv)` and
`trunc((iv-1)+1)`. The emitter now cancels inverse plain constant offsets modulo
the scalar width and reuses identical dominating plain casts through native
operand use lists. Candidate choice follows function layout, independently of
use-list order. New casts start at the first legal point of the selected block
when their operand is already available, allowing reverse expansion requests
to share them. Existing instructions are not moved. Mandatory EH placement,
nonintegral pointer checks and rollback remain enforced. Flagged operations
are excluded from both offset cancellation and cast reuse.

bmha_init drops from nine to seven scalar PHIs, matching Python. A reduced
exit-merge regression passes 40 original/native executions with independent
expected returns and callback traces under normal/zero budgets; the previous
commit fails its one-cast assertion with three casts. Unit tests cover 8-, 64-
and 129-bit arithmetic, modular wrap, poison promises, sibling dominance,
foreign-function uses and failed-emission rollback. All 84 related tests and
Clippy pass. This is not a whole-function execution proof for bmha_init.

All 486 broader and 151 original-sample raw outputs LLVM-verify, with no pass
failures. Raw comparison counts change to 326 exact/16 order-only/144 other
and 98/5/48 respectively. The pinned sample becomes 13/4/29; inline remains
6/8/9, with all 1,107 execution calls and three negative controls passing.
The newly nonmatching cases have individually inspected explanations:

- McCat 05-eks `5_main.ll`, main: a plain truncation precedes two independent
  loads; memory operations retain their relative order.
- Prolangs-C assembler `0_assem.ll`, main: `(iv-1)+1` folds to `iv` modulo i32.
- `lsr_uses.ll`, mixed_phi: `(iv+1)-1` folds to `iv` modulo i64. Its original
  join PHI remains with equal inputs.
- gnugo `9_findsavr.ll`, findsaver: three plain truncations precede calls to
  initmark; their operands were already available and no memory access moves.

Among the 160 raw broader mismatches, 14 now have more scalar PHIs in Rust,
eight fewer and 138 equal. G_do_miller and genG__align11 still have two extra
PHIs each. Counts are triage evidence; full parity remains unproven.
Artifacts: `/tmp/llparse-lsr-cast-reuse-{bench,151,candidates,inline}-01`,
`/tmp/llparse-lsr-cast-reuse-inline-execution-01`, and
`/tmp/llparse_lsr_cast_reuse_{gate,clippy,verify,151_verify,inventory,before}.log`.


## Recognize safe constant shifts in counter provenance

Canonical expansion scales powers of two with a plain left shift. The
congruence provenance guard previously rejected all shifts, including these
emitted shifts with known in-range counts. If the original equivalent counter
had overflow flags, neither candidate qualified as a plain representative.
This left duplicate counters in pcmp, TC and RTC.

The guard now accepts plain scalar Shl with a folded constant count less than
the scalar width, sharing the existing chain-definedness count check. It still
traverses the shifted operand, preserving opaque/cancelled dependency guards.
Flagged, dynamic-count and out-of-range shifts remain excluded. No flag is
stripped and no target cost or search setting changes. Right shifts/division
are outside this extension.

The reduced start regression fails before the fix; both start/step regressions
now share a counter.
Their 350 original/native/expected executions cover wrapping updates with
initial promised multiplies kept within their defined range. Eight guarded
variants check nuw/nsw, variable counts and count-equal-to-width rejection.
A reduced pcmp memory loop adds 48 original/native/expected comparisons under
normal/zero budgets, covering early mismatches and zero-length inputs. The
normal budget requires at most two header PHIs; zero budget may choose a
three-counter fallback but must produce the same result. All 111 related tests
(including private scheduler tests), Clippy, formatting and diff checks pass.

| Function | Rust before | Rust after | Python |
| --- | ---: | ---: | ---: |
| pcmp | 5 | 4 | 4 |
| TC | 13 | 12 | 12 |
| RTC | 15 | 14 | 14 |
| Jacobi | 40 | 39 | 44 |

Only these four functions and Crystal_Cholesky change in the 486-case replay;
Crystal_Cholesky swaps two generated counter names and their references without
changing either recurrence or its PHI count.
All 486 raw outputs LLVM-verify, with no pass failures. Raw counts remain
326 exact/16 operand-order-only/144 other. Inline counts remain 6/8/9 and all
1,107 execution calls plus three negative controls pass.

Eleven broader cases now have more scalar PHIs in Rust, eight fewer and 141
equal among the 160 raw mismatches. Full parity remains unfinished. Remaining
extra cases include offset/phase choices requiring investigation; no runtime
performance equivalence is claimed. Artifacts:

- `/tmp/llparse-lsr-shift-congruence-bench-01/report.json`
- `/tmp/llparse_lsr_shift_congruence_{before,gate,execution,clippy,verify,inventory}.log`
- `/tmp/llparse-lsr-shift-congruence-inline-execution-01`


## Actual corpus checksum: scalar exit phase and vector trip setup

`internet_checksum` in Trimaran netbench-url `2_url.ll` has 14 scalar PHIs in
Rust versus Python's 13. The extra scalar-tail recurrence starts two above the
original residual length. With original header value R and emitted value C,
C = R + 2 modulo i32. Both updates subtract two. Rust's exit expression is
(C - 2) - 2 = R - 2, exactly the original post-update residual. The original
counter remains live through the samesign unsigned comparison against three.
Python leaves that scalar recurrence in its original phase. Rust thus retains
an extra counter; matching results does not eliminate this quality difference.

The vector setup also spells its rounded-down word count differently. For
positive i32 lengths taking the vector path, W = ((n - 2) >> 1) + 1. Python's
bound is W & -16; Rust computes 16 * zext(trunc_i28(W >> 4)). The quotient fits
in 28 bits for this input domain, so the truncation is lossless. Both increment
the vector word index by sixteen and use the same 32 bytes each iteration.
The final carry-fold loop has the same recurrence and bounds.

`scripts/check_lsr_checksum_difference.py` extracts the actual original,
Python and Rust function definitions from a comparison output directory,
retaining instruction promises. It removes reviewed TBAA/loop hints and target
tuning groups to build a host-neutral program with the required LLVM reduction
intrinsic. The oracle independently sums complemented little-endian words
with u64 wrapping, adds the odd byte, folds carries and swaps bytes.

All 2,070 calls over 690 scenarios pass the oracle. Six byte patterns include
zero, all ones, both alternating orders, a linear pattern and deterministic
pseudorandom data. Lengths cover every value 0..96, scalar/vector boundaries,
several longer odd/even sizes through 2,048 bytes, and -1/INT_MIN. Two LLVM-valid
negative controls (wrong return and missing scalar complement) are rejected.
These bounded executions do not cover all lengths/buffers or prove performance.
No new Python bug was found, and the extra PHI remains an open quality item.

Reproduce with:

```sh
python scripts/check_lsr_checksum_difference.py \
  --comparison-dir /tmp/llparse-lsr-shift-congruence-bench-01 \
  --output-dir /tmp/llparse-lsr-checksum-execution-new \
  --llvm-opt /nix/store/liidm35s6v45r15i8gnik7gnjg29k0lj-llvm-21.1.8/bin/opt
```

The output report records the Python revision and hashes of all three source
artifacts. Verified outputs: `/tmp/llparse-lsr-checksum-execution-02`.
Six separate Crystal_Cholesky reruns also produce byte-identical output; the
previous counter-name swap has not reproduced as process nondeterminism.


## Retain a cheap source when selected phase changes provide no sharing

The checksum's extra counter was materialized for a complete formula equal to
its original cheap backedge operand. Register-only own-slot reuse missed this
because the selected register had a different phase and an unfolded offset.
Another selected use already read the same physical source counter. Replacing
both by a shifted counter added a register without eliminating the original
promised counter, which remained live in its comparison.

Application preparation now checks the full single-register formula against
all normalized own-source descriptions, including folded/unfolded offsets.
Types must agree; globals, scaled formulas and IcmpZero rewrites are excluded.
Every selected consumer of that register must be an eligible cheap read of the
same native PHI, identified by SSA identity. An expensive consumer or second
physical counter keeps the selected sharing path. If expansion has already
materialized the register (for example for a chain), use it as before. Otherwise
retain the exact original operand at its own slot. No promise is removed, no
new poison source is introduced, and no target costs/search settings change.
The existing bounded cheap-counter heuristic still applies; this is not
arbitrary whole-expression preservation or detailed backend cost modeling.

The reduced scalar-tail test fails before the fix with two PHIs instead of one.
New integer/pointer regressions pass 288 original/native/expected comparisons,
including normal/zero budgets, retained nsw updates, whitespace scan addresses,
two distinct source counters and sharing with expensive arithmetic. Existing
shared phase, widened compare/address and delayed-PHI tests remain green.
All 114 related tests and Clippy pass, including private scheduler tests.

| Function | Rust before | Rust after | Python |
| --- | ---: | ---: | ---: |
| G_do_miller | 23 | 21 | 21 |
| TreeCCParse | 84 | 83 | 83 |
| internet_checksum | 14 | 13 | 13 |
| list_print_n | 4 | 3 | 3 |
| sgesl | 58 | 54 | 58 |

The 486-case replay has no failures and every raw output LLVM-verifies. Fifteen
functions change. Exact matches remain 326, order-only differences drop 16 to
15, and other differences rise 144 to 145. The newly non-order-only case is
plot2fig alabel: Rust keeps the original pointer P and one P+1 update; Python
uses a P-1 counter and separate P-producing GEPs for the load/update. Both pass
the same current pointer to printf after the whitespace loop. The new pointer
scan regression checks this phase/address relation on 64 prefix lengths under
both budgets. It is not a whole-program execution proof for alabel.

The actual checksum checker still passes all 2,070 calls and both negative
controls, now with 13 scalar PHIs matching Python. Inline counts stay 6/8/9,
with 1,107 execution calls and three negative controls passing. Among the 160
broader raw mismatches, seven now have more scalar PHIs, nine fewer and 144
equal. Remaining excesses: dec_viterbi_F, nodeListPrettyPrint, dbisect, gnugo
main, simulator main, L__align11 and genG__align11 (two extra in the last).
Equal counts do not establish equivalence or runtime performance parity.

Artifacts:

- `/tmp/llparse-lsr-private-phase-bench-01/report.json`
- `/tmp/llparse_lsr_private_phase_{before,gate,application,clippy,verify,inventory,classification_changes}.log`
- `/tmp/llparse-lsr-private-phase-checksum-execution-01`
- `/tmp/llparse-lsr-private-phase-inline-execution-01`


## Share an increment with an already-live PHI in the same phase

Simulator main's original index started at one; the emitted address counter
started at two. The original increment and emitted current PHI therefore had
the same recurrence. Old congruence cleanup only compared current PHIs to
current PHIs, then increments of merged PHIs. It could not remove this pair.

After ordinary congruence cleanup, rebuild recurrence analysis and liveness.
Consider direct Add/Sub/GEP backedge updates whose source PHI has no other live
ordinary user. Match the update's actual expression against an already-live
header PHI using the existing canonical definedness proof. Reject nonintegral
pointers and unequal native types, require dominance of every replacement use,
and perform the existing verified operand transaction. Do not emit arithmetic,
move instructions or change CFG edges. DCE then removes the redundant original
counter. `merged_increments` includes updates replaced by equal-phase PHIs.

Both liveness restrictions matter: the first prototype could revive a dead
original lag chain, or replace an update of a counter with live current-value
users. Existing delayed-counter and shared-phase tests caught these quality
regressions. The final version requires an already-live representative and an
increment-only target, and retains all those tests. No source promise, recurrence
proof or target cost setting is weakened.

A reduced increment/PHI regression fails before the fix with zero replacements.
New tests pass 183 original/native/expected comparisons: 43 signed-boundary
cases with defined nsw updates, and 140 lookahead executions under normal/zero
budgets. The lookahead checker validates results, ordered callback hashes and
callback counts (including zero-valued first callbacks). Six negative variants
reject stronger source promises, different phases/strides, and canceled poison
dependencies in initial values or steps. All 117 related tests and Clippy pass.

Only simulator main changes in the 486-case replay, dropping eight to seven
scalar PHIs, matching Python. Every raw output LLVM-verifies, with no failures.
Raw counts stay 326 exact/15 order-only/145 other. The actual checksum checker
passes all 2,070 calls/two negative controls; inline remains 6/8/9 and passes
1,107 calls/three controls. These are not whole-program simulator executions.

Six broader cases still have extra scalar PHIs: dec_viterbi_F, nodeListPrettyPrint,
dbisect, gnugo main, L__align11 and genG__align11. Among 160 raw mismatches,
six have more scalar PHIs, nine fewer and 145 equal. Counts alone are not a
proof of equivalent output or runtime performance. Full parity remains open.
Artifacts:

- `/tmp/llparse-lsr-increment-phase-bench-01/report.json`
- `/tmp/llparse_lsr_increment_phase_{before,gate,execution,clippy,verify,inventory,changes}.log`
- `/tmp/llparse-lsr-increment-phase-inline-execution-01`
- `/tmp/llparse-lsr-increment-phase-checksum-execution-01`


## Guarded enclosing-counter reuse (2026-10-18)

Stable enclosing current-value sources can now serve offset expressions after
an available, strictly dominating consuming branch. Stability alone does not
establish non-poison: the branch supplies that evidence on entered paths.
Post-increment requests cannot use a current-value alias, and source reuse
retains the actual guarded insertion point rather than canonicalizing it to
an earlier header position. Unsafe seeds, frozen comparisons, unrelated guards
and bypass paths retain the separate counter. Existing promises are preserved.

All 142 focused tests pass, including 140 new original/native/expected nested
executions and cache-order/phase checks; Clippy passes. All 486 corpus outputs
LLVM-verify. Four outputs change: sgesl (54->53 scalar PHIs, Python 58),
Crystal_Cholesky (59->57, Python 65), nodeListPrettyPrint (5->4, Python 4),
and Jacobi (instruction changes, 39 PHIs unchanged, Python 44). Raw comparisons
remain 326 exact/15 order-only/145 other. Among raw mismatches, five have more
scalar PHIs, nine fewer and 146 equal. Remaining extra-PHI cases are
dec_viterbi_F, dbisect, gnugo main, L__align11 and genG__align11.

Inline execution passes 1,107 calls/three controls and the actual checksum
checker passes 2,070 calls/two controls. These checks do not execute every
changed corpus function or prove general equivalence. No new Python bug was
found. Further parity work is paused at the user's request; detailed costs
remain deferred.

Artifacts:

- `/tmp/llparse-lsr-guarded-counter-bench-01/report.json`
- `/tmp/llparse_lsr_guarded_counter_{gate,clippy,verify,inventory,changes}.log`
- `/tmp/llparse-lsr-guarded-counter-inline-execution-01`
- `/tmp/llparse-lsr-guarded-counter-checksum-execution-01`


## Block-local placement review (2026-10-18)

The graph matcher in scripts/lsr_graph_order.py accounts for five cases:
`doMultiSearches`, `findLabelPath`, 05-eks `main`, `fillSearchedValues`, and
Prolangs-C compiler `init`. It establishes a value bijection with identical block,
argument, PHI and opaque-instruction sequences. Only whitelisted total pure
integer/cast/GEP instructions can move within their original block. A final
full-module print comparison preserves operands, types, flags, attributes,
metadata, effects and CFG. Division, memory operations, calls, freeze and
terminators remain anchors. A failed match leaves the case open.

The matcher passes four equivalent-graph tests and rejects 11 distinct/unsafe
mutations, including changed flags, constants, return/call operands, volatile
loads, memory ordering, potentially trapping division placement and duplicate
computations. The triage boundary checker also passes all 14 checks. This does
not change the raw exact-match count or production output.

## Gnugo board-loop review (2026-10-18)

Case `case-00287`, gnugo `main`, has three scalar PHIs in Rust versus Python's
two. In the board-reading loop, Python uses one integer byte offset; Rust uses
a countdown and a shared pointer recurrence with 17 fewer GEP instructions.
For row t and column k, both in 0..18, Python's address is p+19*t+k. Rust's
pointer starts at p+18 and advances by 19, with call offsets -18..0, so its
address is p+(18+19*t)+(k-18), the same byte. Python stops at next byte offset
361; Rust stops when the countdown from 19 reaches zero. Both issue the same
361 calls in the same order. No loop-produced value is read outside the loop.
The source loop's inbounds addresses also stay within the 361-byte board.

scripts/check_lsr_gnugo_difference.py extracts the actual original/Python/Rust
loops using the oracle's value graph and retains their address computations,
flags and loop control. A test-only fscanf replacement checks every destination
and its order and writes a per-index byte pattern. All 1,083 events and final
board contents agree. LLVM-valid omitted-read and shifted-address controls fail
as expected. The callback checks bounds before writing, keeping these negative
controls defined. The full Python/Rust modules compare equal after abstracting
only this reviewed loop and unused pointer setup; an outside-loop store mutation
is detected. Call results are unused, and their stream/format arguments agree.
This is a scoped loop execution and graph review, not a whole-program gnugo run.

Disposition: accounted alternative formula; counter count alone does not justify
forcing the Python choice while target costs are deferred. No production fix or
new Python bug is needed for this case. Artifacts:

- `/tmp/llparse-lsr-gnugo-parity-execution-05/report.json`
- `/tmp/llparse_lsr_gnugo_parity_execution.log`

After these reviews, 20 differences are structurally accounted for (15 operand
ordering and five placement), one has scoped execution and an outside-graph
check, and 139 remain open. Raw comparison counts remain 326/15/145.


## Retained overflow-promise review (2026-10-18)

All 15 promise-only cases are now accounted for. The 21 differing instructions
are integer adds: Rust retains their original `nsw`/`nuw` flags while Python's
replacement arithmetic has no overflow promises. Removing those promises only
as a diagnostic projection, plus the narrow PHI/equality operand normalization,
makes the full Python/Rust graphs equal. Production flags are preserved.

The native diagnostic examples/lsr_promise_provenance.rs snapshots source
instruction identities, properties, operands, dependencies and use sites before
running the pass. Every differing add is the original instruction with identical
properties and direct inputs. Its recursively traversed instruction dependencies
also retain operations, types, metadata links and inputs, including cyclic PHIs.
PHI origins can cross only new, single-predecessor empty forwarding blocks.
Existing source use sites are preserved; netbench-url main only swaps operands
of the same symmetric equality comparison. The two moved updates are ack and
_Z3Ackii (header to latch); their dependency graphs and use sites remain intact.
Every diagnostic pass output canonicalizes exactly to the saved Rust baseline.

Disposition: retained original promises, not newly strengthened arithmetic.
For executions satisfying the original overflow promises, the flagged and
unflagged adds compute the same bits. Where an original promise is violated,
Rust retains the input's poison behavior and Python may weaken it. This review
is scoped to that difference; it does not prove the entire pass or equate
arbitrary poisoned-input behavior. No flag weakening or production fix is
needed to force textual agreement. This is not a Python bug.

Seven native audit tests reject changed promises, direct/transitive inputs,
new users, unsafe operand swaps and nonempty forwarding blocks. The graph-triage
checker passes its original 14 checks plus three promise-review scope checks,
including changes outside the selected function. Clippy, Ruff and formatting
pass. Reproduce with:

```sh
cargo build --example lsr_promise_provenance
python3 scripts/review_lsr_promises.py \
  --comparison-dir "$LSR_BASELINE" \
  --provenance-binary "${CARGO_TARGET_DIR:-target}/debug/examples/lsr_promise_provenance" \
  --output-dir /tmp/lsr-promise-review
cargo test --example lsr_promise_provenance
```

The case ledger retains all 21 per-instruction audit results and source hashes.
Artifact: `/tmp/llparse-lsr-promise-review-03/report.json`.
The remaining open count is 124; raw comparisons are still 326/15/145.


## Block and PHI layout review (2026-10-18)

Three more equal-inventory cases are structurally accounted for: pmul,
getopt and gen_crc_table. Optional layout matching in scripts/lsr_graph_order.py
pairs reachable blocks by a deterministic traversal of the entry and ordered
CFG edges. It never derives block identity from names or counts. Typed PHIs can
be paired within their simultaneous prefix; equal-type ambiguity retains source
order, and a full-module graph comparison checks every incoming predecessor and
value association. All flags, attributes, metadata, call/memory/trapping-operation
order and mapped operand edges remain exact. Unreachable-region matching is
not attempted by this optional rule.

The pmul difference is block layout. Getopt and gen_crc_table change PHI order
and independent pure placement. Three equivalent layout tests pass; five
mutations of PHI inputs, branch edges, effects or properties are rejected.
Existing four placement positives, 11 negative controls and all 17 triage/
promise-scope checks pass. Raw counts and production output remain unchanged.

The remaining three equal-inventory cases are open with specific causes:
_Z9summarizev matches only after both placement and diagnostic promise removal;
emptyTT reassociates byte GEPs; find_byte_order shifts pointer phase. None is
closed by equal instruction inventories. The overall open count is now 121.


## Combined promises and pointer-formula review (2026-10-18)

All three remaining equal-inventory cases are accounted for. No production
rewrite is needed to force their textual output to match.

### summarize: placement plus a retained promise

Case case-00015, _Z9summarizev, matches only after both pure-placement pairing
and diagnostic promise removal. The paired add's original Rust position is
retained when pairing, so the native source audit checks the actual instruction,
not its projected position. It retains its input identity, exact properties,
operands, dependency graph and original users. Native output still matches the
saved baseline. The combined reviewer rejects changed computations and promise
changes outside the selected function. Artifact:
`/tmp/llparse-lsr-mixed-promise-review-01/report.json`.

### emptyTT: plain byte-GEP association

Case case-00131 commutes (base+constant)+index into (base+index)+constant for
six GEP pairs. Both sides use plain i8 GEPs, i64 indices, integral 64-bit default
pointers and no wrap/inbounds promises or attachments. The inner pointer has
only its outer GEP as a user, so its changed intermediate address is unobserved.
The variable index is already available. Modular byte-address addition agrees;
all reloads of he, branches and stores keep their dependencies and order. After
this projection, the complete module graphs match under the established layout
and pure-placement rules.

Nine actual-function runs (original/Python/Rust across three byte patterns)
check all 1,050,011 table bytes, 64 surrounding guard bytes, he and the reset
hits/posed counters. Each pattern covers every i8 value. The independent oracle
keeps bytes whose low five bits equal 31; otherwise it subtracts those bits if
below 16, or subtracts four. This also exercises the final three-byte tail.
Omitted-store and wrong-offset mutants LLVM-verify and fail the oracle.

### find_byte_order: a compensated pointer-counter phase

Case case-00309 has two pointer recurrences. Python starts C at base+4, updates
C+4 and loads at C. Rust starts D at base, updates D+4 and loads at D+4.
C=D+4 is maintained each iteration, so the addresses agree. The reviewed
projection requires a stable global base, plain byte GEPs and a constant step
of four. The old PHI may feed only its load and update; its initialization and
update may feed only that PHI. No pointer value can escape the phase adjustment.
Move only the pure initial address computation to supply the adjusted load;
keep every memory operation and instruction property. All other module IR then
matches under the established graph bijection.

The full original/Python/Rust functions pass 2,268 calls across 756 scenarios.
Independent expectations cover empty/short/31-entry terminated tables, repeated
entries, full-width integer boundaries, direct and byte-swapped matches, misses,
non-Boolean initial flags and six pointer-alias patterns. Check all table words,
arguments, payload guards and the final high-byte flag. Argument aliases include
repeated argument cells, the flag and known-size cells; sequential swaps are
modeled in order. Omitted-store and wrong-address mutants LLVM-verify and fail.

Reproduce both execution reviews with:

```sh
python3 scripts/check_lsr_pointer_differences.py \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-pointer-review \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_pointer_formulas.py
```

The projection guards pass two positive and 13 scope/flag/use/width checks;
existing graph and triage checks pass. The combined promise reviewer adds three
pairing checks. Ruff passes. Execution artifacts and source hashes:
`/tmp/llparse-lsr-pointer-review-01/report.json`.
There are 118 open cases. Raw comparisons remain 326/15/145; no new Python bug
was found. These are scoped graph/actual-function checks, not a general proof
of pass equivalence on arbitrary LLVM programs.

## 2026-10-18 — Group formula/cleanup cases and account for fifteen

Review all 105 remaining formula/cleanup cases from the pinned saved corpus.
The diagnostic reviewer validates each Python/Rust source hash before editing
private graphs. It tries the following projections in sequence, then requires
the **entire module graph** to match under the existing pure-placement and
optional reachable-CFG/typed-PHI bijection. Matching inventories alone never
accounts for a case.

### Projection scope

- **Dead pure operations:** fixed-point removal of unused scalar integer
  arithmetic/casts/comparisons, GEPs and known scalar integer min/max intrinsics.
  Preserve memory, division/remainder, freezes, general calls and PHI cycles.
  Intrinsic calls must have matching integer signatures, no bundles or unusual
  calling convention, no operand/result contracts and no convergence/control
  attributes. Removing an unused poison-producing arithmetic result does not
  consume poison. No live operation loses a promise.
- **Stable reuse:** exact same-block instruction sharing, with identical
  operands, types and flags and no attachments. Reject undef/poison leaves and
  arguments without noundef; follow pure dependencies and PHI cycles with known
  leaves. Repeated uses of one freeze result are stable; independent freezes
  cannot be merged. GEP sharing additionally requires plain byte GEPs in the
  integral 64-bit default address space. Do not move operations across blocks.
- **Empty forwarding blocks:** a non-entry block contains only a plain,
  attachment-free unconditional branch and has one predecessor identity.
  Rewrite destinations and successor PHI incoming blocks together; reject
  blockaddress/other users and ambiguous parallel-edge PHI associations.
  Multiple switch edges from one predecessor are accepted only if the
  successor has no PHIs.

### Accounted cases

| Rule | Cases |
| --- | --- |
| Dead pure cleanup | case-00017 main; case-00115 buildGraphFromPaths; case-00143 ptou; case-00145 ptod; case-00146 pimod; case-00205 main; case-00243 HORNERS; case-00370 Array2D_double_delete; case-00395 outputQuery; case-00407 driver |
| Stable reuse after cleanup | case-00329 parse; case-00330 ssplit; case-00331 map; case-00354 bpnn_dump |
| Empty forwarding after cleanup/reuse | case-00335 ReadDict |

The ten dead-cleanup cases remove only Python leftovers: And/Add/Shl/casts
and outputQuery's unused llvm.umax.i64 call. Reuse accounts for three/one
repeated Python GEPs in parse/ssplit, three Python versus two Rust shifts in
map (plus a dead Python extension), and two Python extensions in bpnn_dump.
ReadDict collapses one Python and two Rust forwarding blocks; its repeated
switch destinations have no successor PHI association to preserve.

All fifteen full-module graph checks pass, and all thirty projected modules
LLVM-verify. The focused checks cover live results, general calls, volatile
loads, division, call contracts/control attributes, unstable choices, freeze
identity, changed operands/flags, protected branch metadata, PHIs and parallel
edges. Reciprocal operand/use links and instruction parents are checked after
mutation. Existing placement/layout and triage/promise-scope checks also pass;
Ruff and diff checks pass. These are diagnostic-only changes, so no native
build or broad pass replay is needed.

### Open groups and limits

The other 90 cases remain open: address scale/width 32, pointer phase/sharing 22,
integer phase/exit 17, scale/mask seven, counter negation five, casts three,
intrinsic bounds two and CFG preparation two. Group names describe features
for investigation, not established causes. The four extra-counter and nine
fewer-counter cases from the separate initial groups remain open as well.

No memory or external-call inventory difference was found in these 105 cases.
Only three cases change the inventory of known pure min/max calls:
Misc_flops main and Misc_whetstone main remain open after dead bound cleanup;
outputQuery is fully accounted for. Equal effect inventories do not prove
that their arguments, addresses, order or control dependencies agree. The
full-graph requirement checks those properties in the fifteen accounted cases.

The next bounded family is five countdown negations: case-00456, case-00457,
case-00459, case-00463 and case-00477. Initial inspection suggests opposite-sign
counters with compensated updates and zero tests; every affected use and exit
still needs checking. P_file_parse and initEamPot also need CFG preparation
review because empty-edge cleanup alone does not make their graphs agree.

Reproduction is in the parity plan. Verified report:
`/tmp/llparse_lsr_formula_families_verified_02.json`; projected modules and LLVM
verification stderr: `/tmp/llparse-lsr-cleanup-review-02/`. Projection changes,
source hashes and witness hashes are retained in the case ledger. Overall
open count falls **118 -> 103**; raw counts stay 326/15/145. Production output
is unchanged, and no new Python bug was established.

## 2026-10-18 — Account for five negated-countdown cases

The five cases contain eight differing recurrences:

| Case / function | Width and steps | Additional promise review |
| --- | --- | --- |
| case-00456 _Z10test_listsv | Two i64 counters, step one | One retained original nuw/nsw add |
| case-00457 main (lists) | One i64 counter, step one | None |
| case-00459 main (lists1) | One i64 counter, step one | One retained original nuw/nsw add; Python's nneg extension |
| case-00463 main (C++ random) | Two i32 counters, steps one/eight | None |
| case-00477 main (C random) | Two i32 counters, steps one/eight | None |

### Counter relation and scope

Python has C(0)=start and C(n+1)=C(n)-K. Rust has R(0)=-start
and R(n+1)=R(n)+K. Thus R(n)=-C(n) modulo 2^width for every
iteration, including wrapping starts. Their current and next zero tests agree.
The checked projection requires exactly two PHI incoming edges, a unique entry
and latch, and a plain negative-step add. The PHI has only that update as a
user; the update has only its PHI backedge and one eq/ne-zero comparison as
users. That comparison controls the latch branch. There are **no counter
live-outs, effect operands or other reads** to compensate.

The PHI, update and comparison cannot carry promises or metadata. Negating
initialization and reversing the update add introduces no wrap assumptions.
All body computations, effects, early exits, exception edges and terminator
metadata remain in place. No freeze is moved or merged. For the first lists
counter, initialization is -(X+1)=-1-X: fold only the plain, unannotated add,
using X once in the new expression and preserving its existing other uses.
Flagged initial computations are retained as operands of an explicit negation.
The sign relation preserves poison propagation; the plain initial identity
neither shares independent undef choices nor removes an operand occurrence.

After this projection, **the complete module graphs match** under the established
placement/layout pairing and the separately checked promise rules below. This
accounts for every affected use and exit, including the invokes in the list
cases. All ten projected modules LLVM-verify. Rust still emits one setup
negation per variable counter; choosing a cheaper sign with accurate x86 costs
is explicitly deferred. Both versions use the same number of recurrences and
updates. These are accepted alternative formulas, not new exact matches.

### Promise evidence

The native source-identity audit confirms the two differing Rust nuw/nsw adds
retain their original instruction, properties, operands, recursive dependencies
and users. Fresh native outputs match the saved Rust baseline. Promise pairing
uses original Rust block/instruction positions captured before diagnostic graph
rewrites. Any other flag difference, an outside-function difference or a
failed provenance field rejects the review.

In lists1, Python extends a PHI of 1000000 and llvm.smax.i32(x, 1).
Every defined incoming value is nonnegative, so its zext nneg promise already
holds. A separate narrow proof follows acyclic PHIs, nonnegative constants and
signed-max constant bounds. It rejects negative/undef inputs, unsigned max and
cycles; it does not globally discard nneg. Poison inputs remain poison with or
without this promise. This is the only additional diagnostic promise discharge.

### Execution and controls

The reduced harness checks **5,120 scenarios / 15,360 calls** across the original
countdown form, its actual graph projection and the negated form. It covers
every i8 start, steps one/eight, direct and start+1 origins (including wrapping),
and fuel limits 1/2/7/32/257. The independent integer oracle checks iteration
count, normal-zero versus early exit, an ordered rolling checksum, the observed
original start, stored checksum and surrounding guards. Starts that never hit
zero with step eight are bounded by the independent early exit. Wrong phase,
wrong step and omitted-store variants LLVM-verify and fail this oracle.

The actual C random main is also checked: **141 scenarios / 423 original,
Python and Rust calls**. Preserve its arithmetic, branches, memory and promises;
remove reviewed target tuning and TBAA/loop hints for host execution. Control
strtol through a requested-input stub and replace the one variadic printf
interface with a fixed-signature value capture. Check return status, final RNG
state, exact double value and exactly one output call. Independent LCG results
cover seeds 0/42/139967, small counts and eight-iteration boundaries through
4097, plus i64 inputs that truncate to positive i32 counts. Actual wrong-phase
and omitted-state-store variants LLVM-verify and fail. This tests the actual
computation with controlled interfaces, not libc formatting or the C++ library.
The other four corpus functions have graph evidence and the reduced relation
checks; their full C++ library behavior was not executed here.

Focused tests cover sign/step/folding positives, ten projection guards, four
whole-graph effect/origin/phase/update mutations, negative and cyclic range
proofs, and all required native provenance fields. Existing graph, triage and
cleanup checks pass with Ruff and diff checks. No production IR changes; no
broad pass replay or native rebuild was necessary.

```sh
python3 scripts/review_lsr_counter_negation.py \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-negation-review \
  --provenance-binary "$LSR_PROVENANCE_BINARY" --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_counter_negation.py
python3 scripts/check_lsr_counter_execution.py \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-counter-execution \
  --llvm-opt "$LLVM_OPT"
```

Verified graphs/provenance: `/tmp/llparse-lsr-counter-negation-review-04/report.json`.
Execution evidence and five negative controls:
`/tmp/llparse-lsr-counter-execution-05/report.json`. Source, witness and execution
artifact hashes are retained in the ledger. Open reviews fall **103 -> 98**:
four counter excesses, nine reductions and 85 remaining formula cases. Raw
comparison counts stay 326/15/145; no new Python bug was established. Next
investigate the four extra-counter cases at their first divergent pass stage.

## 2026-10-18 — Fix current-read reuse in the extra-counter group

Review the four counter-excess leads against fresh pinned Python output. All
four Python outputs still match the saved baseline. This identifies a native
cleanup gap in dbisect, case-00160; the complete function remains open because
other formulas still differ.

### dbisect: reuse the address counter's increment

The address counter D starts at the shifted outer value and decrements by one.
A second counter C starts at D(0)-1 and also decrements by one. Its current
signed comparison can read D's already-available decrement: C(n)=D(n)-1.
The original early cleanup supported replacing an increment by an equal PHI,
but did not implement this reverse current-read case. In the full pipeline,
retired source users additionally blocked the all-use dominance check until
old source/temporary LCSSA uses were removed. The opportunity is available in
the final graph even when increment placement reports no movement.

The fix matches current reads against live direct integer updates with literal
constant steps. Reuse requires the existing canonical source-definedness proof,
matching recurrence/type and dominance over **every** replaced use. The
constant-step restriction prevents shifting from cancelling an opaque initial
dependency; symbolic strides need a separate stronger proof. Stronger source
promises and cancelled poison dependencies remain disallowed. Dead source
counters cannot be revived. Each successful edit rebuilds liveness, recurrence
analysis and source proofs before another replacement. The rewrite moves no
instruction. Ordinary DCE retires the disconnected counter cycle.

A focused current-read check also runs after source/LCSSA retirement and late
increment placement when those stages changed the graph. It adds its merged
PHIs and removed instructions to the existing per-loop report; it does not
rerun candidate generation or target costing.

The actual dbisect output loses **one PHI and two adds**. Both versions now have
23 scalar PHIs. Other cast and address formulas remain different, so the case
moves to `remaining_formulas_after_reuse_fix` and stays open. Original ledger
hashes/inventories remain the saved 549b8446 baseline; `current_increment_review`
records the new output hashes, inventory and scope separately.

### Reduced regressions and Python comparison

Both direct cleanup and nested-pipeline regressions fail before the fix and
pass afterward. The nested reproducer keeps the early floating comparison,
current signed latch test, inbounds source address, promised original decrement
and enclosing recurrence from the observed pattern. It has one inner counter
after the fix. Actual pinned Python also uses one inner counter, while choosing
an additional enclosing shifted counter; the complete printed outputs still
differ. Freeze that Python result with its revision/source/output hash manifest.

New tests check ten rejected cases: stronger update/initial promises, a
cancelled poison dependency, symbolic steps, unavailable update placement,
wrong phase, early current reads/live-outs and a dead source. Two independent
replacements and a second no-op cleanup check proof rebuilding. Existing poison,
phase, debug-use and nonintegral-pointer guards remain covered.

The direct fixture passes 8,192 scenarios / **16,384 original/Rust calls** with
all i8 starts, four signed bounds, four bounded trip counts and early exits.
An independent wrapping oracle checks the returned observation. The nested
fixture passes 375 scenarios / **1,125 original/Python/Rust calls**, checking
both exit paths and enclosing iterations against independent table results.
These executions cover the reduced patterns, not the full dbisect application.

### Other counter-excess leads

- **dec_viterbi_F, case-00082:** block 42 still has four Python versus five Rust
  PHIs. The extra pointer counter carries the second memcpy/store destination;
  Python forms that destination from the first pointer plus an invariant
  offset. The Rust shape trades a pointer/update for address arithmetic. Other
  loop formulas still need review before accounting for the entire function.
- **L__align11, case-00411:** block 124 still has two versus three PHIs. Rust
  separates a zero-test counter from the invariant-plus-count address counter,
  while retaining the original i32 exit value.
- **genG__align11, case-00412:** blocks 71 and 151 retain one versus two and two
  versus three PHIs respectively. Address and zero-test origins differ; the
  tail also retains the original i32 exit value.

These observations identify counter roles; they do not prove complete
semantics or establish whether a candidate is missing. Keep the three cases
open. Detailed target costing remains deferred.

### Validation and artifacts

All **486 Rust replay outputs LLVM-verify**. Exactly one changes: dbisect.
The other 485 are byte-identical to the saved baseline, so existing reviewed
case evidence remains applicable. Replay takes 48.081 seconds, versus the
previous approximately 49-second run. No performance hotspot is established.
Fresh Python/Rust outputs for all four leads independently LLVM-verify. Raw
broad counts remain 326 exact, 15 operand-order-only and 145 other differences.

Nix tests pass: congruent IVs (19), application (21), expansion (13), chain
expansion (16), increment placement (6), PHI edges (8), native pipeline (7).
LLVM verification/execution is enabled for these checks. Clippy with warnings
as errors, rustfmt and diff checks pass. No new Python bug was established.

Artifacts:

- `/tmp/llparse-lsr-current-increment-replay-01/report.json`
- `/tmp/llparse-lsr-extra-counter-review-02/report.json`
- `/tmp/llparse-lsr-nested-current-comparison-01/report.json` (one remaining
  output difference, including the documented enclosing-counter choice)
- `tests/fixtures/lsr_current_increment_reuse.ll` and
  `tests/fixtures/lsr_nested_current_increment{.ll,.python.ll,.json}`
- `/tmp/llparse-current-increment-{neighbor-tests,pipeline-tests,clippy}.log`

There are still **98 open function reviews**: three extra-counter cases, nine
reductions, dbisect's remaining formulas and the other 85 formula-family cases.
Fixing this one gap does not establish full pass parity. Next review the three
cast-width/reuse cases with the same use/definedness requirements.

## 2026-10-18 — Review the cast-width/reuse group

The three cast-only inventory leads include other graph differences. Account
for case-00381 runTestbench; keep case-00291 showboard and case-00369
new_Array2D_double open in the pointer-phase family.

### runTestbench

Python recomputes two sext i32-to-i64 conversions of the same noundef function
argument. Rust uses the identical extension already present in the entry block.
The diagnostic shares only scalar integer casts with equal opcode, both types,
operand identity and flags, no attachments, and stable inputs. The source must
precede the target in the same block or come from a dominating block. Nothing
moves across a branch or call. Undef inputs and distinct freeze choices remain
excluded by the stable-input rule; a sibling block cannot supply a cast.

After sharing those two extensions, removing the unused Python zext nneg,
and the existing guarded pure/empty-forwarder cleanup, **the entire module
graphs match**. All call/memory operands, promises, effects and incoming-edge
associations remain checked. Both projected modules LLVM-verify. Dropping the
unused nneg result does not consume its poison or discard a live promise.
This is a graph argument over the actual function, not an execution claim.

The focused checks add dominating/sibling-block, input-definedness, opcode,
flag and metadata guards, reciprocal-use checks and idempotence. The complete
105-case cleanup replay now accounts for sixteen cases under these projections
(the previous fifteen plus runTestbench); all thirty-two projected modules
LLVM-verify. Five countdown cases have separate, stronger review evidence in
the ledger and remain accounted for there. Ruff and diff checks pass. This
step changes only diagnostics and records; production code remains at the
current-read reuse milestone.

### Reclassified pointer cases

- showboard's duplicate truncation can be shared, but its pointer origin also
  changes. Python's pointer is @p+322+19*n; Rust's is @p+19*n, with each GEP
  offset increased by 322. Every affected read and update still needs checking.
- new_Array2D_double has an unused extension, plus a backwards cleanup load
  whose -8 offset moves from initialization to the per-load address. The
  current scoped pointer rules do not account for that complete graph yet.

Neither case is closed merely from these observed identities. The full Rust
replay at the preceding production milestone leaves all three functions
byte-identical, so their saved source hashes remain current.

Verified report: `/tmp/llparse_lsr_dominating_cast_review.json`; witnesses:
`/tmp/llparse-lsr-dominating-cast-review-01/`. Reproduce with the cleanup-review
command in the parity plan. The case ledger retains per-side projection
counts/hashes and the reclassification evidence.

Open reviews fall **98 -> 97**. The pointer-phase family has 24 cases; the
cast-width/reuse group is reviewed. Raw counts remain 326/15/145. No new Python
bug was established. Next review the two newly identified pointer-phase cases.

## 2026-10-19 — Account for showboard and new_Array2D_double

Both formerly cast-group leads now have complete graph and execution evidence.
Their whole module graphs match after the narrowly checked projections below,
plus established stable pure sharing. **No instruction flags are removed.**
All four projected modules LLVM-verify. Production code remains unchanged from
3a429368; these two outputs were byte-identical in that 486-case replay.

### showboard: address origins and bounded exit predicates

Three scalar address counters have constant origins: Python starts at zero,
while Rust starts at -57/-95/-95, each advancing by 19. Fold three private
Python global-base offsets into the observed byte-GEP offsets. Normalize
Rust's scalar origins to zero and compensate every derived address by the old
origin. The current indices may feed only their update and plain byte GEPs;
the update may feed only the backedge after the exit proof below.

The final pointer loop has C=@p+322+19*n versus D=@p+19*n. Add 322 to every
constant GEP read offset, and move the private initial GEP to compensate the
single formerly direct load. The initializer and update have no extra users;
no changed pointer may escape without compensation. Source byte GEPs must be
unflagged and unattached, with i64 indices and integral 64-bit default pointers.
The same restrictions apply to private global-base folding. Retain all
memory/call order and properties, including each store or pointer read.

There are also three different exit-counter origins. For each sole-backedge
EQ/NE predicate, solve the first exiting iteration of its literal constant
recurrence exactly modulo its integer width. The trips are **3, 5 and 5** in
both outputs. Use the existing 32-bit display counter to express that same
exit, checking every compared/candidate update through the horizon for NSW/NUW
poison and rejecting an earlier matching value in the candidate's period.
Only the sole branch condition can consume the comparison; early exits retain
an agreeing prefix. Bound this diagnostic rule to at most 256 iterations and
scalar widths at most 64. Counter values, displayed numbers, flags and body
computations remain unchanged. This is a bounded recurrence proof, not an
assumption that counters of different widths always have equal periods.

Stable sharing removes one duplicate Python truncation and the same 54 plain
GEP duplicates on both sides. After these projections, the full module graph
bijection checks every other value, operand, property, effect and CFG edge.

Actual original, Python, Rust and both projected functions pass **320 calls
over 64 scenarios**. Compare stdout byte for byte across all five versions.
An independent board oracle checks all 361 cell glyphs, nine star points,
row order/numbers, header and captured-piece text. Check that board bytes and
all color/capture globals remain unchanged after each call. Patterns include
all byte values as well as all-empty/white/black/unknown boards; color switches
include ordinary and default cases; capture counts include i32 boundaries.
Use host printf/puts/putchar with the actual function bodies, preserving their
instruction promises and semantic function attribute groups; remove reviewed
TBAA/loop hints and target tuning for host execution. Wrong-address and shorter
first-loop variants LLVM-verify, execute without faults and fail the oracles.

### new_Array2D_double: a private backward-load offset

Python initializes C=(base-8)+index, updates C-8 and loads at C. Rust initializes
D=base+index, updates D-8 and loads at D-8. Thus C=D-8 on every iteration. Move
only the private constant initialization GEP to the load, preserving the number
of arbitrary base/index operand occurrences. The PHI may feed just that load
and its update; both initial GEPs and the update are private to this recurrence.
No pointer value escapes. Keep the load/free order, flags and incoming edges.
Removing one unused Python extension completes the full graph match.

Actual original, Python, Rust and both projections pass **345 allocation calls
over 69 scenarios**. A thin allocator calls real malloc, tracks requested byte
sizes/order and can inject null returns; real allocations stay fresh. Check
successful table/row layout and all matrix cells after writing distinct row/cell
markers, plus result/null, allocation-size hash, allocation count and internal
free count. Cases include first-allocation failures and defined later-row
failures. The input itself has an unbounded, out-of-bounds cleanup for failures
in row zero/one; those executions are excluded. This is inherited input behavior,
not a new Python-port finding, and the graph projection still preserves that
cleanup's address sequence. Oversized-row and null-result controls remain
LLVM-valid/defined for the selected scenarios and fail the oracle.

A separate valid bounded backward-load loop passes **150 original/projected
checksum calls** with positive/negative indices, interior bases and varying
trip counts. This directly exercises the offset move on a defined load path.
A zeroed compensation offset verifies and fails the checksum oracle.

### Boundaries, execution and reproduction

The new fixed-trip normalizer passes **5,150 original/projected calls** with
wrapping starts, 3/5-trip exits, EQ/NE, early exits and the 256-trip limit.
Independent expectations check iteration count, exit kind and the observed
unchanged display counter. Its wrong-trip control verifies and fails.

Focused graph checks cover four pointer projections and idempotence, twenty
scope/flag/use/layout guards, and fixed-trip NE, wrapping/poison, unreachable
modular bounds, candidate periods, iteration limits and extra predicate users.
Reciprocal operand/use links and parents are checked. Existing pointer,
placement/layout and cleanup checks pass; Ruff and diff checks pass. The six
negative execution controls all LLVM-verify and fail their intended oracle.

```sh
python3 scripts/check_lsr_pointer_phases.py
python3 scripts/review_lsr_pointer_phases.py \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-pointer-phases \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_pointer_phase_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-pointer-phases \
  --output-dir /tmp/lsr-pointer-phase-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-pointer-phases-review-01/report.json` and
`/tmp/llparse-lsr-pointer-phase-execution-03/report.json`. The case ledger
retains source/projection hashes, each applied projection, exact trip proofs
and execution artifact hashes. Open reviews fall **97 -> 95**. Raw broad
counts remain 326/15/145; no new Python bug. Next triage the remaining 22
pointer-phase/sharing cases with the established rules and inspect unmatched
uses or phases explicitly.

## 2026-10-19 — Triage pointer leads and account for four string phases

Apply the established pointer, fixed-trip, stable-sharing and forwarding-block
rules to all **22** remaining pointer-phase/sharing leads. A failed graph match
leaves a case open. Four additional matches share one checked recurrence rule:

```
Python: C = [base+S, C+S]; read C; carry C+S
Rust:   D = [base,   D+S]; read D+S; carry D+S
```

On iteration n, both observed pointers are base+(n+1)*S. The diagnostic removes
Python's private initial GEP, changes only the PHI origin, moves its existing
plain update before the earliest latch read and redirects every such read to
that update. Require equal literal initialization/update offsets, an integral
64-bit plain byte-GEP layout, a unique preheader/latch, private initializer and
update, stable dependencies and all current reads in the latch. Reject PHI/edge
reads and any current read elsewhere. Each observed pointer, including a stored
or passed pointer, retains its value; no memory operation or call moves.
Preserve all flags and attachments. Stable-input checks reject undef choices
and bare loaded pointer origins rather than assuming them stable.

This accounts for S_wordcpy, TreeCCHashString, bstr_i and strcmpic. All use S=1
and a noundef argument origin. After this rule and the recorded established
cleanup/CFG projections, their **complete module graphs match**, checking all
operands, effects, flags, predicates and live-outs. The eight projected modules
LLVM-verify. Rust already uses the existing update for the read, so these four
differences establish no missing native transformation or Python correctness
bug. A whole-function graph check is required; the recurrence alone does not
account for other differences in an unmatched function.

Execute the actual input, Python and Rust bodies and both projected witnesses:

| Function | Scenarios | Calls | Independent check |
| --- | ---: | ---: | --- |
| S_wordcpy | 537 | 2,685 | Exact copied prefix and terminator; every byte in the destination including guard bytes |
| TreeCCHashString | 537 | 2,685 | Signed-byte polynomial hash modulo 32 bits |
| bstr_i | 538 | 2,690 | Binary prefix accumulation modulo 32 bits; null and invalid-character exits |
| strcmpic | 821 | 4,105 | Signed-byte case-fold comparison, mismatch/terminator position and return value |

The **12,165 calls** cover empty strings, all 256 byte values, embedded zeroes,
invalid binary/word characters, different prefix lengths, long wrapping hashes
and binary values, case-fold matches and mismatches, and unequal string lengths.
Use zero-padded buffers and a controlled ctype table with valid signed-byte
indices, word/space flags and uppercase flags. This tests the supplied ctype
interface, rather than host locale behavior. Keep original instruction promises
and semantic function/call attributes; remove only reviewed target tuning and
TBAA/loop hints for host execution. S_wordcpy uses separate input/output buffers;
the graph proof preserves effect order and operands for other defined aliasing
patterns, which are not separately executed here.

Two wrong reader increments per function (raw Rust and projected Python) are
LLVM-valid, remain defined in the padded inputs, and fail their oracle: **eight
negative controls**. Select the update actually feeding the byte load, never
a destination update. Unit checks cover positive/negative/nonunit steps,
stored-pointer compensation, early-header exits, reciprocal links, idempotence
and eleven stability/flag/use/layout rejections. Existing pointer, bounded-trip,
cleanup, placement/layout and triage checks plus Ruff/diff checks pass.

The other **18 pointer leads remain open**. The ledger retains each applied
rule, source hashes and graph outcome, including partial rewrites that do not
establish a match. S_skipword and encode have loaded pointer origins declined
by the stability guard. The fsm constructor has further unmatched structure
after two eligible recurrences; do not account for the function from those two
rewrites. These are the next investigation leads, not confirmed bugs. Detailed
x86 costs remain deferred; production is unchanged from 3a429368.

```sh
python3 scripts/check_lsr_pointer_increment.py
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-pointer-family \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_pointer_increment_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-pointer-family \
  --output-dir /tmp/lsr-pointer-increment-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-pointer-family-review-01/report.json` and
`/tmp/llparse-lsr-pointer-increment-execution-02/report.json`. The ledger stores
all reviewed source/witness hashes and execution artifact hashes. Open reviews
fall **95 -> 91**; the original-family remainder falls 82 -> 78. Raw broad
comparison counts stay 326/15/145. No full pass rerun is needed for this
diagnostic-only change; the previous 486-output replay remains applicable.

## 2026-10-19 — Account for loaded pointer origins in S_skipword and encode

Both cases use the previously reviewed C=[base+S,C+S] versus D=[base,D+S]
phase choice, with S=1 and S=2 respectively. Their base is a pointer-load result,
so ordinary stable sharing deliberately declined it. Each exact result is also
used directly as the address of a nonempty scalar load **before initialization**.
A load's pointer must be well defined; reaching the initialization after that
access establishes the same loaded SSA value without undef/poison choices.
This follows the [LLVM load semantics](https://llvm.org/docs/LangRef.html#load-instruction)
and LLVM's `handleGuaranteedWellDefinedOps`/`programUndefinedIfUndefOrPoison`
logic in the local `llvm/lib/Analysis/ValueTracking.cpp`.

The diagnostic accepts only that exact pointer-load result, directly consumed
by a positive-width integer load, strictly before the initializer in the same
block or in a dominating block. A different load from the same slot, a freeze,
a derived address, stored pointer data, an empty access, a sibling-path witness
or an access after initialization does not establish this proof. The caller
supplies the established instruction only to this recurrence check; ordinary
CSE/cast sharing retains its previous stability rules. Keep the original load,
its memory properties and every existing pointer occurrence; never reload the
mutable cursor slot as a substitute for its original SSA result.

After the existing private pointer-phase rule and recorded cleanup/CFG rules,
**both complete module graphs match** with all flags, effects, operands and
incoming edges retained. All four projected modules LLVM-verify. Rust already
shares the increment for the reads in these cases, so this is an accounted
formula choice, not a new native transformation or Python bug.

| Actual function | Scenarios | Calls across input/Python/Rust/both projections | Independent checks |
| --- | ---: | ---: | --- |
| S_skipword | 537 | 2,685 | Exact final cursor, empty strings, all signed/unsigned byte values, word/nonword prefixes and early termination |
| encode | 296 | 1,480 | Independent item hash/bucket, insertion/collision/equivalence paths, result pointer, IDs, flags, counts, vectors, bucket heads and helper arguments |

S_skipword uses controlled signed-index ctype data and a mutable cursor slot,
which the actual function updates while keeping its original loaded pointer.
encode uses nonempty/empty/prematurely terminated i16 symbol lists, varied
item costs, integral pointer fields converted to integer hash contributions,
reversed lists and varied lengths. Its controlled list/equivalence interfaces
exercise insertion, a matching existing state, a colliding different tag and
a failed equivalence check. A null tag exercises the hash bypass. The grammar
prefilter and vector-reallocation branches are checked by the complete graph
match but are not executed; unexpected allocation/free calls trap. The harness
keeps enough vector capacity and supplies valid item indices and list storage.
It does not claim arbitrary external-helper or grammar behavior coverage.

Four negative controls double the actual reader increment in raw Rust and
projected Python. Their padded byte/i16 inputs keep the accesses and termination
defined; all controls LLVM-verify and fail the cursor or mapping oracle. The
**4,165 positive calls** retain source instruction promises and semantic
attributes, removing the same reviewed target tuning/TBAA/loop hints as before.
The six positive phase/escape fixtures and nineteen rejected guards pass;
all **31 source/projected fixtures** LLVM-verify. Tests check idempotence,
reciprocal links, same-block/dominating witnesses, lack of witness leakage into
ordinary CSE, and each rejected witness category. Existing graph, cleanup,
pointer, bounded-trip and triage checks and Ruff/diff checks pass.

The 22-case pointer review still matches all four previously accounted string
functions with **unchanged witness hashes**. It also finds two eligible
loaded-base recurrences in set_fderives, but that complete graph still differs;
retain the function as open and investigate cross-block update placement next.
Other unreviewed pointer uses remain open. No production code changed; the
486-case Rust replay from 3a429368 remains applicable.

```sh
python3 scripts/check_lsr_pointer_increment.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-consumed-pointers \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_loaded_pointer_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-consumed-pointers \
  --output-dir /tmp/lsr-loaded-pointer-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-consumed-pointer-review-02/report.json` and
`/tmp/llparse-lsr-loaded-pointer-execution-01/report.json`. Source/witness hashes,
local projection counts and execution artifact hashes are retained in the
ledger. Open reviews fall **91 -> 89**; pointer leads **18 -> 16**. Raw broad
comparison counts remain 326/15/145, and detailed target costs remain deferred.

## 2026-10-19 — Account for set_fderives update placement

The two private loaded-base phases are covered by the previous proof. The
second loop's remaining placement difference is within its block; the first
loop places the same constant +2 byte update in the latch in Python and in the
header in Rust. Canonicalize this **one cross-block update** by moving the
existing plain GEP after all header PHIs. Its operands are the header PHI and
a literal constant, available at that position. The header dominates the
latch; the selected root is stable or locally proved well defined by a direct
consuming load before loop entry. No operand, use or effect changes. The plain
GEP has no flags or metadata, so an additional unused computation on an early
exit does not add an observable effect. Reject incompatible layouts, variable
steps, unstable roots, unproved loaded roots and placement before EH pads.

After the two phase projections, this placement and established local/layout
rules, **the whole set_fderives module graph matches** with all flags and opaque
operations retained. Both witnesses LLVM-verify. This accounts for the function;
the previous two partial rewrites by themselves did not. Rust already uses the
shared updates, so no native transform or Python correctness fix is needed.

Execute the actual input, Python, Rust and both projected set_fderives bodies
for **565 calls across 113 grammars**. Nonterminal counts are selected from
0/1/2/3/7/31/32/33/65, crossing both matrix-word and rule-word boundaries.
Grammars include empty rule lists, self edges, chains, cycles, terminals,
multiple rules per symbol and varied first-symbol targets. All rule-list tails
contain negative sentinels, making both normal and doubled reader steps
terminate in allocated storage. Pointer loads, memory effects, scalar promises
and function attributes from the actual bodies remain intact.

A thin allocator supplies real zeroed fresh allocations, records requested
sizes and frees the actual first-set allocation through a checked wrapper.
The controlled RTC interface first compares **every incoming first-set word**
with an independent grammar-derived matrix, preserving a mismatch flag. It
then supplies a separately computed reflexive transitive closure. Check every
final derived-rule word, returned global pointer, word count, allocation size
and allocation/free/RTC call count. The original external RTC implementation
is not ported or claimed tested by this harness. A wrong first-loop reader
cannot be hidden by the supplied closure, because the initial matrix mismatch
persists in the final oracle.

Execute with **ntokens=0**. For positive token counts the inherited input forms
an `inbounds` pointer before the start of its allocation; the ordinary
allocator interface does not give that biased address defined semantics.
These executions avoid that input issue. The guarded graph comparison still
covers arbitrary token-dependent operands structurally; no execution coverage
for positive token counts is claimed. This is an original LLVM input issue,
not a Python-port bug.

Four LLVM-valid controls double either reader increment in raw Rust or
projected Python. All remain defined in the negative-padded rule lists and fail
the first-set or derived-set oracle. Forty-five source/projected guard fixtures
LLVM-verify, including eleven new placement rejections and three motion cases.
They check that updates stay after PHIs, effects remain in their blocks, local
consumption does not leak into ordinary CSE, and repeated projection is inert.
Existing pointer, cleanup, graph and triage checks and Ruff/diff checks pass.

The placement projection also changes witnesses for earlier string functions.
Rerun their actual input/Python/Rust and both new witnesses: **16,330 calls and
twelve defined controls pass** across the six earlier functions. The current
pointer review matches seven complete graphs; all fourteen witnesses verify.
The other fifteen graphs remain open, including partial eligible placement in
examboard. No full pass replay is needed: production remains at 3a429368.

```sh
python3 scripts/check_lsr_pointer_increment.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-pointer-placement \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_pointer_placement_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-pointer-placement \
  --output-dir /tmp/lsr-pointer-placement-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-pointer-placement-review-01/report.json` and
`/tmp/llparse-lsr-pointer-placement-execution-02/report.json`; prior-function
regressions: `/tmp/llparse-lsr-pointer-placement-string-execution-01/report.json`
and `/tmp/llparse-lsr-pointer-placement-loaded-execution-01/report.json`.
The ledger records hashes and scopes. Open reviews fall **89 -> 88**; pointer
leads **16 -> 15**. Raw counts stay 326/15/145. Next inspect pointer reads outside
the latch, beginning with the fsm constructor; detailed costs remain deferred.

## 2026-10-19 — Account for the fsm constructor's constant field addresses

The fsm constructor already fits two stable private pointer-phase rewrites.
Its remaining reads in Python use `(D+12)-8` for the target i32 field twice and
`(D+12)-4` for the character byte once. Rust reads `D+4` and `D+8` directly.
Fold these **three nested constant offsets**, keeping the +12 updates observed
by the next iteration and the next-record source load. All pointer reads,
transition stores, maximum-state calculations and exiting tests are retained.

The diagnostic requires a stable root and two plain, unflagged, unattached byte
GEPs with integral 64-bit pointers/indices. Add their constants modulo 64 bits.
Reusing the root operand cannot split undef choices because it is stable;
bare or loaded unknown roots, flags, metadata, variable offsets, narrower index
layouts and nonintegral spaces are declined. Do not erase a still-observed
inner pointer. A guarded chain walk reaches the same form irrespective of
block layout; subsequent dead cleanup can erase only genuinely unused pure
instructions. No memory effect or existing inner value is changed.

With these offsets and the recorded two phase/cleanup/layout projections,
**the complete constructor module graphs match**, preserving all flags and
opaque calls/properties. Both witnesses LLVM-verify. Rust already expresses
these addresses directly, so no missing native transformation or Python
correctness bug is established.

Execute the actual input/Python/Rust and both projected constructors for
**1,185 calls across 237 edge tables**. An independent last-write-wins oracle
checks every pointer cell in every allocated state, including all unassigned
cells being null. Test the empty edge table, the original sample, every valid
character 0..127, state zero as a destination, duplicate transitions, varied
state counts and edge-list lengths up to 63. Check the allocated byte count,
one allocation call, vtable identity, stored state-array pointer and null spare
object field. Real fresh allocations start with nonzero bytes; the actual
constructor must zero the table. The harness frees each allocation afterward.

Retain original instruction promises, semantic parameter/return/call attributes
and the constructor's personality reference. Supply a known vtable identity,
a successful real array-allocation interface and an unused personality stub;
no exception execution or class destruction is claimed. Original source IDs
are positive until the sentinel, destination IDs are valid and character bytes
are 0..127; negative signed characters would not meet these scenarios' original
inbounds indexing assumptions. Input and object buffers are separate.

Four LLVM-valid controls, in raw Rust and projected Python, read the character
from defined zero padding instead of its actual byte or omit the transition
store. Both changes stay within allocated objects and fail the cell oracle.
Seventeen source/guard/witness fixtures verify and check modular constant
addition, chain/idempotence, shared inner-pointer preservation, reciprocal
links and eleven guard rejections. Existing phase/placement/cleanup/graph checks,
Ruff and diff checks pass. The seven previously accounted pointer witness pairs
have **unchanged hashes** after adding this rule, so their prior execution
reports remain applicable without another pass or execution replay.

```sh
python3 scripts/check_lsr_pointer_formulas.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-pointer-offsets \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_pointer_offset_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-pointer-offsets \
  --output-dir /tmp/lsr-pointer-offset-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-pointer-offsets-review-02/report.json` and
`/tmp/llparse-lsr-pointer-offset-execution-01/report.json`. The current family
review matches eight full graphs and verifies all sixteen witnesses. Fourteen
pointer leads remain open. Open reviews fall **88 -> 87**; raw broad counts stay
326/15/145 and production stays at 3a429368. Next inspect inverse read phases
and derived origins, beginning with alabel. Detailed target costs remain deferred.

## 2026-10-19 — Account for alabel's inverse pointer phase and live-out

Python carries C=[base-1,C+1] and observes C+1; Rust carries D=[base,D+1] and
observes D. Crucially, the observation includes the final **printf label
pointer**, not just the loop load. Rebase the current PHI to D, replace every
plain +1 GEP read with that current value, and use the private initial GEP as
the new D+1 latch update. Only the recurrence edge receives this increment;
ordinary readers and other outgoing uses receive D. Erase the old read GEPs.
No effect or existing read moves, and all flags remain intact.

Require a private unflagged/unattached initializer at base-S and a plain literal
nonzero +S update. Every current PHI use must be an unflagged/unattached +S byte
GEP; any direct current escape, different offset, flag or metadata blocks the
projection. The origin and step must sum to zero modulo 64 bits. Check the
unique preheader/latch shape, stable dependencies and integral 64-bit byte-GEP
layout. The initializer's original arbitrary base occurrence is retained in
the PHI, with no new load/freeze/unknown choice. The rule also checks negative
and nonunit steps and outgoing pointer reads in its fixtures.

After this phase and established cleanup/layout rules, **the whole alabel
module graphs match**; both witnesses LLVM-verify. The previous eight pointer
witness pairs retain exactly the same hashes. Rust already carries the observed
current pointer, so no missing native transform or Python bug is established.

Execute actual original/Python/Rust and both projections for **4,640 calls over
928 scenarios**. Host printf emits the real function's formatted fields and
label bytes. An independent oracle checks every byte, including the horizontal
alignment, three-decimal rotation, bounded finite-style coordinates, skipped
whitespace prefix, control/high-byte label contents and final terminator.
All 256 byte values, empty labels, embedded zeroes, multiple whitespace classes,
long prefixes and horizontal/vertical branches are represented. A controlled
signed-index ctype table and draw interface make their behavior explicit.
Check the return value, exactly one draw event, and bitwise preservation of all
eleven numeric globals, including negative zero. Numeric styles have finite
values and nonzero scales so both FP-to-int conversions are defined. General
draw_line effects and undefined numeric inputs are not claimed executed.

Four defined LLVM-valid controls target the live-out and event oracles in raw
Rust and projected Python. Advancing only the escaped printf pointer by one
byte still returns normally but fails the independent stdout oracle; the
padded input keeps it valid and terminated. Omitting the draw call preserves
stdout and fails the draw-event check. This distinguishes a correct loop load
from preservation of all observed pointer uses and other effects.

Sixty-four phase/placement source/guard/witness fixtures LLVM-verify. The new
inverse-phase checks add three step/live-out positives and thirteen rejected
stability, origin, step, privacy, property, read-offset and layout cases, with
reciprocal links and idempotence. Existing pointer, cleanup and graph checks
plus Ruff/diff checks pass. No production code changed from 3a429368.

Apply the current pointer/cleanup rules to **all 87 previously open saved
cases**, including other inventory groups. Only alabel obtains a full graph
match; no broader equivalence or bug is inferred from the failures. The saved
dbisect output remains a superseded baseline, with its separate production
reuse milestone still authoritative. This read-only triage does not rerun the
pass or relabel other open cases. The family report now matches nine full
graphs and verifies all eighteen witnesses; thirteen pointer leads remain open.

```sh
python3 scripts/check_lsr_pointer_increment.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-inverse-pointers \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_inverse_pointer_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-inverse-pointers \
  --output-dir /tmp/lsr-inverse-pointer-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-inverse-pointer-review-02/report.json` and
`/tmp/llparse-lsr-inverse-pointer-execution-01/report.json`; all-open triage:
`/tmp/llparse-lsr-all-open-pointer-triage-01.json`. The ledger retains hashes,
projection counts, execution scope and artifact hashes. Open reviews fall
**87 -> 86**; raw comparison counts stay 326/15/145. Next inspect shared global
base/address-index origins in RESET_DEVICES. Detailed target costs remain deferred.

## 2026-10-19 — Account for shared global/index origins in RESET_DEVICES

Python uses a shared `DEVICE+8` base and an i64 byte index [0,+16] ending at
4096. Rust uses DEVICE and index [-4096,+16] ending at zero, with +4096/+4104
read offsets. Both use one counter and update; the difference combines global
association, index origin and exit-test origin.

For each stable `(global+A)+I`, introduce an unshifted `global+I` at the same
insertion point and retain the original indexed result as that address plus A.
The shared global+A remains intact for any other observers until dead cleanup.
No effect or existing result changes. Require plain unflagged/unattached byte
GEPs, stable operands and integral 64-bit pointers/indices.

Extend the guarded constant i64 index rule to literal **EQ/NE** predicates:
I=[K,I+S] becomes J=[0,J+S]. Add K to every derived constant address offset;
subtract K from each literal comparison bound, for both current and updated
counter reads. Equality is preserved by this bijection modulo 64 bits at every
iteration, including wrap, without a bounded-trip assumption. Ordered and
`samesign` predicates, metadata, arithmetic promises, variable starts/steps/
bounds, scalar live-outs and unadjusted pointer reads are declined. The old
address-only mode remains conservative and unchanged in scope. All uses are
validated before any rewrite. Stable plain zero byte GEPs then become their
base; observed inner pointers and opaque effects are retained.

In RESET_DEVICES this produces an index starting at zero and ending at 4096 on
both sides, with effective status addresses DEVICE+J and file addresses
DEVICE+J+8. All 256 iterations, both preliminary special-entry stores, branch
predicates, loads/stores and fclose operands/order agree. **The complete module
graphs match** after these checked projections and established cleanup/layout
rules; both witnesses LLVM-verify. No flags are removed. Relative target costs
of choosing a zero exit versus shared-base setup remain deferred; no machine
cost equality is claimed and no missing native transformation is established.

Execute actual input/Python/Rust and both projected reset bodies for **720 calls
over 144 complete device tables**. Check every state, padding word and cleared
pointer, plus the entire ordered close log and count. Status patterns include
0/1/2/-1, i32 boundaries and mixed values. Handle patterns include empty, only
the two preliminary-cleared entries, first/last ordinary entries, all entries,
strides, alternation and repeated opaque handles. Return both success/failure
codes from a controlled close interface; the original code clears the slot in
either case. The interface reads handle IDs without retaining pointer values
and never deallocates, preserving the input's nofree/capture contracts. Actual
FILE resource lifetime behavior is not exercised. See the
[LLVM nofree contract](https://llvm.org/docs/LangRef.html#function-attributes).

Reduced loops add **1,008 original/projected calls over 504 scenarios**, testing
current and updated addresses, observed current predicates and EQ/NE exits.
Origins include signed boundaries and wrapping starts, steps include +8/-8/+16,
and memory is compensated into a valid aligned data array. Independent rolling
checksums cover both loads and the observed predicate on every iteration.
Four actual controls omit a close or end one entry early; two reduced controls
shift a bound or compensation incorrectly. All six controls LLVM-verify, remain
within allocated storage and fail the intended state/effect/checksum oracle.

Forty-three source/guard/witness fixtures verify, with five positive cases and
33 rejected stability, flags, metadata, escaping-use, ordered-predicate,
variable-bound and layout cases. Check both comparison operand orders, stable
sharing while preserving other inner observers, zero identity, reciprocal links
and idempotence. The corpus reviewer now checks reciprocal operands/uses and
instruction parents before and after each side's rewrites as well.
Existing phase/placement/cleanup/graph/triage checks and Ruff/
diff checks pass. The nine previously matched family witness pairs and both
showboard/new_Array2D_double follow-up pairs retain their hashes. The current
family review matches ten whole graphs and verifies twenty witnesses.

All **86 formerly open saved cases** were checked under the extended rules.
Only RESET_DEVICES obtains a new full match. getmove/suicide and several address
scale leads have partial origin rewrites but remain open. The saved dbisect
baseline is still superseded by its separately recorded production milestone;
this read-only triage does not rerun or redefine that result.

```sh
python3 scripts/check_lsr_global_indices.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-global-indices \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_global_index_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-global-indices \
  --output-dir /tmp/lsr-global-index-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-global-index-review-03/report.json` and
`/tmp/llparse-lsr-global-index-execution-03/report.json`; all-open triage:
`/tmp/llparse-lsr-all-open-global-index-triage-01.json`. The ledger records hashes,
applied rules, execution scope and artifact hashes. Open reviews fall **86 -> 85**;
pointer leads **13 -> 12**. Raw counts stay 326/15/145 and production at 3a429368.
No Python bug. Next investigate shared pointer origins under variable indexed
reads, beginning with examboard, and the remaining getmove/suicide phases.

## 2026-10-19 — Account for stable pointer views and indexed bases

The diagnostic pointer projection now preserves arbitrary current-pointer
observers while changing a private recurrence's origin:

```text
C = phi(base+K, C+S)   ->   D = phi(base, D+S)
every original C read  ->   view = D+K
```

Reuse the private initializer as the view, placing it after every header PHI
and before ordinary instructions. Redirect all old current uses, including
stores, returns, variable indexed addresses and other PHIs' incoming-edge
uses. Only the private backedge update uses D directly. At iteration n, both
the original C and view are base+K+n*S modulo the 64-bit pointer index width;
the same root provenance and strict poison dependencies are retained.
Require the checked unique preheader/latch, private initializer/update,
literal nonzero K and literal S, stable root, integral AS0 pointer/index width
64, and plain unflagged/unattached byte GEPs. Decline exception-pad placement,
unstable roots, dynamic steps, observed initializers/updates and other layouts.
Ordinary sharing still rejects unknown loaded/call pointer origins.

Also permit stable roots in the existing shared-base association:
`(base+K)+I -> (base+I)+K`. Keep the observed outer result and any other
observers of base+K unchanged. Require stable strict operands; an unknown
argument or undef choice cannot be reassociated under this rule. The prior
global-only mode remains available. Subsequent constant/zero-offset cleanup
and full graph comparison retain every flag, opaque operation and CFG edge.

This accounts for four pointer origins and 24 indexed-base associations in
**examboard**, and one noundef argument-base association in **bmh_init**.
Both complete module graphs match and all four witnesses LLVM-verify.
No native missing transformation is established; setup/address target costs
remain deferred. Production code is unchanged.

Execute the actual input, Python, Rust and both projected bodies:

- **examboard: 4,200 calls / 840 scenarios.** Check every board/liberty byte,
  both capture counts and coordinate pairs, mymove, eval count and color.
  Controlled eval writes the supplied liberties and changes mymove, exposing
  effect ordering. Cover byte patterns, colors 0/1/2/3/255/256/-1, no/single/
  many captures, edge positions and signed-safe counter boundaries. Four
  LLVM-valid controls omit a board clear or eval; they remain defined and fail.
  General eval implementations are outside the execution claim.
- **bmh_init: 1,740 calls / 348 patterns.** Check the pattern pointer/length,
  all 256 skip entries and skip2 against independent last-write-wins results.
  Include every nonzero byte, repeated/alternating patterns, embedded NUL and
  vector/tail boundary lengths through 129. Empty input has explicit prefix
  storage for the original pattern[-1] read; arbitrary unprefixed empty input
  and huge lengths are not claimed defined. Host strlen is used. Four defined
  controls omit vector initialization or change the sentinel and fail.

Twenty-eight source/guard/witness fixtures verify, covering positive/negative
steps, stable global/argument roots, multiple leading PHIs, incoming-edge uses,
escaping current pointers and rejection of unstable choices, properties,
dynamic steps, metadata and layouts. Links and idempotence pass. Existing
scope, graph, cleanup and triage checks, Ruff and diff checks pass. Eight of
ten prior family witness pairs retain their hashes. The changed
TreeCCHashString/fsm witnesses pass the four-string suite (12,165 calls/eight
controls) and constructor suite (1,185 calls/four controls), respectively.
The family review now matches twelve graphs and verifies 24 witnesses.

The reviewer gains `--all-open` to apply the same rules to every open ledger
case, pin source hashes and flag superseded baseline outputs. Checking all
85 formerly open cases also finds full matches for **sturm, fillrand and
zeromatrix**. Keep those three open pending actual-function execution review.
PSEUDO_BYTE/stringappend and getmove/suicide have partial rewrites only and
remain open. The old dbisect baseline stays superseded by its production fix.

```sh
python3 scripts/check_lsr_indexed_pointer_origins.py --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --pointer-family \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-indexed-pointers \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_indexed_pointer_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-indexed-pointers \
  --output-dir /tmp/lsr-indexed-execution --llvm-opt "$LLVM_OPT"
python3 scripts/review_lsr_pointer_phases.py --all-open \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-all-open-pointers \
  --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-indexed-pointer-review-02/report.json`,
`/tmp/llparse-lsr-indexed-pointer-execution-02/report.json` and
`/tmp/llparse-lsr-all-open-indexed-pointer-triage-01/report.json`. The ledger
retains hashes, applied projections, execution scope and artifact hashes.
Open reviews fall **85 -> 83**, pointer leads **12 -> 10**. Raw comparison
counts stay 326/15/145 and production at 3a429368. No new Python bug.
Next execute the three stable-base matches, then return to remaining phases.

## 2026-10-19 — Execute the remaining stable indexed-base matches

The same stable-base association gives full matches for **sturm, fillrand and
zeromatrix**. No additional projection or production rewrite is needed. Twelve
Python associations across sturm's three noundef array arguments, two in
fillrand's destination and one in zeromatrix's pointer table explain the
differences after established constant/zero-offset and guarded cleanup. All
flags, opaque effects and CFG edges remain in the complete graph checks; six
witnesses LLVM-verify. These are accounted alternative address expressions;
equal detailed target costs are not established.

The new execution runner uses all five actual bodies (input/Python/Rust and
both projections), pins input/output/projection hashes and the Python revision,
and rejects superseded baseline outputs. The independent checks cover:

| Function / environment | Calls | Scenarios | Checked behavior |
| --- | ---: | ---: | --- |
| sturm | 3,510 | 702 | Ordered negative-pivot count, four-way unrolling/tails, nonpositive bypasses |
| fillrand, original four-byte cache | 2,500 | 500 calls in 150 sessions | Cached bytes and all persistent state; no regeneration |
| fillrand, explicit eight-byte backing | 5,500 | 1,100 calls in 150 sessions | Regenerated bytes, seeds/flag/count/cache across sequential calls |
| zeromatrix | 4,620 | 924 | Entire backing allocation and pointer table, including guards and aliasing |

sturm's scalar oracle follows the source recurrence with ordinary binary64
operations and an independent ordered-negative count. Exercise n through 65,
every unrolled/tail residue, signed zero, finite patterns, quiet NaN/Inf and
3,763 zero-pivot steps selecting the fabs/epsilon branch. The complete bodies
only read their three arrays and call llvm.fabs. Four controls replace a
diagonal base with the equally sized b-array base or return zero. All addresses
stay allocated/aligned and counts in range; every control verifies and fails.
Huge iterations, signaling NaNs and exception-state observation are not tested.

fillrand sessions vary both seed initialization paths, full-width seed values,
cache counts 0..4, output offsets and negative/zero/odd/even lengths through 65.
Check all 160 destination bytes, both i64 seeds, initialized flag, count and
every cache byte after **each** call, with state carried between calls.
Six defined controls omit an output byte (both storage configurations) or
perturb a random multiplier (wide backing); all verify and fail. The masks and
logical shifts bound each flagged seed update below signed overflow even from
full-width initial seeds. Byte comparison is defined locally in LLVM, avoiding
a host memcmp dependency unavailable to this lli configuration.

### Input corpus defect: fillrand assumes a 32-bit unsigned long

This defect predates both passes. The saved input itself contains:

```llvm
@fillrand.r = internal unnamed_addr global [4 x i8] zeroinitializer, align 8
; In the random-regeneration path:
store i64 %value, ptr @fillrand.r, align 8
```

The local aesxam.c source declares `static char r[4]` and writes through
`*(unsigned long*)r`. On the corpus's LP64 target that becomes an eight-byte
write beyond the four-byte allocation. Alignment does not enlarge the object.
Python and Rust both retain it; this is **not a new Python/Rust pass bug**.
The four-byte tests use explicitly controlled cached states and do not execute
regeneration. Additional tests give that global explicit eight-byte backing,
preserving all five function bodies while making regeneration defined. Neither
set claims the original whole program's regenerating path is defined.

zeromatrix covers nonpositive bypasses, rows through 33 around eight-way unroll
boundaries and widths through 65. The independent footprint oracle checks all
15,360 backing bytes and 40 table pointers, with distinct, reversed and shared
row maps and nonzero prefix/tail guards. Four controls omit a memset or repeat
the seventh row for the eighth address. Every address stays allocated/aligned;
all controls verify and fail. Large allocations and partially overlapping
rows with different offsets are outside this execution scope.

```sh
python3 scripts/check_lsr_stable_base_execution.py \
  --comparison-dir "$LSR_BASELINE" \
  --projected-dir /tmp/llparse-lsr-all-open-indexed-pointer-triage-01 \
  --output-dir /tmp/lsr-stable-base-execution --llvm-opt "$LLVM_OPT"
```

Report: `/tmp/llparse-lsr-stable-base-execution-02/report.json`. All **16,130
calls and fourteen defined controls** pass. The ledger records graph witnesses,
source/artifact hashes and the corpus storage limitation. Open reviews fall
**83 -> 80**, address-scale/width leads **32 -> 29**. Raw counts remain
326/15/145 and production stays at 3a429368. Next identify common causes in the
remaining address-scale/width leads before adding more diagnostic rules.

## 2026-10-19 — Combine graph projections with retained source promises

Checking all 80 open saved cases after the established graph projections finds
two cases whose only residual difference is one overflow promise each:

| Case / function | Graph simplification | Residual Rust instruction at raw coordinates |
| --- | --- | --- |
| case-00016 / test0 | One stable base association, seven constant offsets, stable sharing and forwarding blocks | Add nuw nsw, block 15 position 3 |
| case-00458 / list_print_n | One exact stable duplicate add and forwarding blocks | Add nuw nsw, block 4 position 0 |

Python weakens each add to plain arithmetic. Fresh native identity audits show
that Rust retained the **original instruction** with unchanged properties,
operands, recursive dependencies and original uses. Same block and position
also hold. Fresh native outputs canonicalize exactly to the saved baseline.
These are combined structural/provenance reviews, following the existing
placement-plus-retained-promises rule; no new native optimization is missing.

The two counters start at zero, increment by one and take their backedges only
when the increment is below a signed i32 limit (also requiring another condition
for the list). The body counter is inductively in [0, INT_MAX-1]: the increment
fits both signed and unsigned i32; a backedge implies it is at most INT_MAX-1.
The loaded test0 limit can change across external calls but cannot exceed
INT_MAX. This also directly accounts for the retained promises' definedness.

Factor promise pairing into one shared helper used by both the countdown and
pointer reviewers. Capture raw Rust coordinates **before** any deletion or
block collapse, and preserve printable witnesses **before** private flag
removal for pairing. Every remaining promise difference must refer to a
surviving original selected instruction with unchanged raw promise bits.
The native audit then checks identity/properties/inputs/uses/dependencies.
Reject synthesized instructions, promises changed by the projection, changes
outside the selected function and any other differing graph/effect/operand.
Reciprocal operand/use links and parent links are checked around projections.

The pointer reviewer exposes explicit `--allow-retained-promises` and
`--provenance-binary` options plus selected `--case` IDs. `graph_matches` stays
**false** for these two cases; `graph_accounted` records the combined proof.
All four executable witnesses keep every flag and LLVM-verify. Without the
explicit audit mode both cases stay open and emit no witness. No actual test0
timing/printf or C++ stream runtime execution is claimed here; full graph pairing
retains every call, indirect callback, exception edge, operand and property.
The common base/sharing rules already have their recorded execution coverage.

New checks cover raw coordinate mapping across deletion/block collapse,
flag preservation in witnesses, equal promises, changed computation,
outside-function changes, synthesized instructions and altered promises.
Rebuild the native audit through Nix and rerun all five countdown reviews:
all ten witness hashes are unchanged and every module verifies. Existing
counter/range/provenance tests and triage checks pass, as do Ruff/diff checks.

```sh
nix develop path:. -c env CARGO_TARGET_DIR=../llparse_rusty_target \
  CARGO_INCREMENTAL=0 cargo build --example lsr_promise_provenance
python3 scripts/review_lsr_pointer_phases.py --all-open \
  --allow-retained-promises \
  --provenance-binary ../llparse_rusty_target/debug/examples/lsr_promise_provenance \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-projected-promises \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_difference_groups.py
python3 scripts/check_lsr_counter_negation.py
```

Reports: `/tmp/llparse-lsr-all-open-projected-promises-01/report.json` and
`/tmp/llparse-lsr-projected-promise-counter-regression-01/report.json`.
Only these two cases qualify among all 80 formerly open cases; others stay open.
The superseded dbisect baseline remains explicitly marked. Open reviews fall
**80 -> 78**, address-scale/width leads **29 -> 28**, integer phase/exit leads
**17 -> 16**. Production remains at 3a429368 and raw counts at 326/15/145.
No new Python bug. Next inspect byte versus element counter units in
Crystal_pow and related cases.

## 2026-10-19 — Account for bounded byte/element counter units

Crystal_pow initializes two fixed stack arrays using a byte counter [0,+32] in
Python and an element counter [0,+4] with an eightfold address scale in Rust.
The diagnostic projection now accounts for this family using a finite-exit
proof, preserving every observed value and every instruction promise:

```text
I = phi(0, I+S), observed only through I<<K
D = phi(0, D+(S<<K)), each old I<<K read becomes D
EQ/NE exit: compare I+S with B  ->  compare D+(S<<K) with B<<K
```

Require a private plain positive power-of-two step S, one latch EQ/NE exit,
uniform plain shifted reads and a stable loop-invariant bound. Prove **B>0**,
**B divisible by S**, and **B<<K fits the counter width**. Then the first exit
is B/S iterations, before either recurrence wraps, and each observed value is
identical by induction. Earlier exits remain valid. Raw current/update escapes,
different scales, arithmetic promises/attachments on the recurrence or reads,
unsupported bounds, unreachable regions and unsafe placement are declined.
This is not a general modular cancellation rule: multiplication by a power of
two is not injective modulo the full width.

Unsigned interval analysis uses constants, extensions, nonwrapping truncations,
logical shifts and selected masks. Dominating ICmp branch arms constrain inputs
only when the chosen arm has the tested branch as its **sole incoming edge**.
A dominating successor alone can also be entered via the other arm. Check both
predicate/operand orders, signed/unsigned conditions and both branch arms;
inconsistent guards are declined. No arithmetic flag supplies a range assumption.
Keep a new invariant bound at the preheader, preserving the same strict
dependencies when combining plain nested shifts.

In Crystal_pow, the guards give n in [4, INT_MAX] for vector initialization.
The aligned element bound is [4,2147483644]; eightfold scaling stays below
2^34 and gives Rust's diagnostic byte step 32. Both scalar remainder counters
also normalize from step 1 to 8 with bounds [1,3]. The prior checked base rule
now accepts ordinary AS0 allocations with constant nonnegative counts as stable
pointer identities. Allocation effects and distinct identities remain intact;
dynamic/inalloca/swifterror roots stay outside this leaf rule. This permits
three shared-base associations and nine constant offsets across the two stack
arrays and input pointer. **The complete module graphs match with flags intact**;
both witnesses LLVM-verify. Byte/element selection with detailed x86 costs stays
deferred; no missing production transformation is established.

Validation:

- **640 exhaustive i4 predicate/arm/order checks**, a misleading diamond and
  **180 expression-range checks** validate the interval rules.
- Four EQ/NE/literal/narrow positives and 19 property/wrap/escape/phase/
  unreachable guards preserve links and fixture idempotence. All **27 source,
  guard and witness modules verify**. A narrow guard rejects the concrete case
  whose scaled bound wraps despite a representable scaled step.
- **3,134 reduced original/projected calls** check every observed shifted store,
  rolling return value and early-exit phase, including i8 signed-bit crossing.
  Two controls drop an observed store value or incorrectly double the exit
  bound; both stay finite and in allocated storage, verify and fail the oracle.
- **1,800 actual input/Python/Rust/projected calls** across 360 Crystal_pow
  scenarios use host pow and LLVM fmuladd. Check the returned element with an
  independent binary64 oracle, quiet NaN/Inf classification and 1e-12 absolute
  tolerance. Use n=4..12: smaller n leaves that stack element uninitialized,
  larger n exceeds the fixed arrays. Four initialized/in-bounds return-address
  or pow-scale controls verify and fail. Unobserved local stack cells, errno
  and FP exception state are not separately exposed; complete address coverage
  rests on the graph proof and reduced execution.
- All twelve prior pointer-family witness pairs retain hashes. sturm and
  zeromatrix's tail witnesses change under the same unit rule; both complete
  graphs still match and their actual execution suites pass. Together with the
  unchanged fillrand witnesses, that suite passes **16,130 calls/14 controls**.
  Static allocation identity guards and existing phase/cleanup/graph/triage
  checks, Ruff and diff checks pass.

Checking all **78 formerly open cases** finds only this new complete graph
match. sgesl, Crystal_Cholesky, several constant-bound main loops, mkmatrix and
the superseded dbisect baseline have partial unit projections and stay open.
In particular, Crystal_Cholesky now has three checked unit projections; its
remaining formulas are the next investigation.

```sh
python3 scripts/check_lsr_counter_units.py --llvm-opt "$LLVM_OPT" \
  --output-dir /tmp/lsr-unit-execution
python3 scripts/review_lsr_pointer_phases.py --all-open \
  --comparison-dir "$LSR_BASELINE" --output-dir /tmp/lsr-unit-review \
  --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_counter_units_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-unit-review \
  --output-dir /tmp/lsr-unit-actual-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-counter-units-review-02/report.json`,
`/tmp/llparse-lsr-counter-units-execution-03/report.json`,
`/tmp/llparse-lsr-counter-units-actual-execution-02/report.json` and
`/tmp/llparse-lsr-all-open-counter-units-triage-01/report.json`.
The ledger preserves source/projection/report/artifact hashes and scope.
Open reviews fall **78 -> 77**, address-scale/width leads **28 -> 27**.
Production remains at 3a429368, raw counts 326/15/145. No new Python bug.

## 2026-10-19 — Share equivalent pointer recurrences; execute open Cholesky

Crystal_Cholesky's raw outputs have 65 counter PHIs in Python versus 57 in
Rust. Stable origin compensation exposes eight exact duplicate pointer
recurrences. Extend the existing current-value view rule to shared initializer
GEPs and initializers defined in a block dominating the preheader. Preserve
every original initializer and its other observers; create a fresh header
`D+K` view when the initializer cannot be privately relocated. The current
recurrence still shifts by a constant modulo the integral 64-bit index width,
and its private update stays unobserved outside the backedge. All flags,
attachments and unrelated effects stay intact. Other phase rules retain their
private-initializer guards.

Coalesce pointer PHIs in the same header only when each has `[base, GEP(self,S)]`
with the exact same stable base, incoming edges, pointer type and literal byte
step. Equality follows inductively on every iteration, including wrap. Require
plain AS0 byte GEPs and metadata-free PHIs; reject unstable/independent undef or
freeze roots and different steps/properties/layouts. Update values can have
observers: aliasing the current PHI preserves their existing computation and
placement. Guarded dead/duplicate cleanup can expose inner initializer equality
after an outer recurrence is shared; repeat until no further PHIs coalesce.
Keep memory operations and independent freeze choices separate.

For Cholesky this accounts for **all eight pointer-counter count differences**:
Python projects 17 origins (ten previously private, seven shared/dominating),
then shares eight PHIs and retires eight unused GEP updates. Both projected
outputs have 82 total PHIs, 57 counter PHIs and 15 pointer PHIs. **The complete
graphs still differ.** Python has two i3 representations where Rust has two
additional i64 PHIs, a conditional-entry countdown and other scalar phase/
promise differences. Move the case out of the unexplained counter-count group
into remaining formulas after pointer sharing, keeping its review open.
sgesl shares one duplicate pointer recurrence but retains four counter gaps
(projected counter counts 57 versus 53); its review also stays open.

The corpus reviewer now offers `--keep-open-witnesses`: verify and save full
unmatched projections for execution while retaining `graph_matches=false`,
`graph_accounted=false` and `review=open`. LLVM validity and execution evidence
are independent of a complete graph proof. Both open pairs (four witnesses)
verify, enabling actual-function validation before every scalar difference has
been normalized.

The Cholesky runner executes **all five actual bodies** against an independent
scalar memory oracle with IEEE division and FMA accumulation: **1,680 calls over
336 scenarios**. Check every matrix/vector cell, exact bits outside a separately
computed write footprint, and written numeric results with
`1e-10*(1+abs(expected))` tolerance plus NaN/Inf classification. No executed
body carries fast-math promises. NaN payloads and FP exception state are outside
the observations.

- n=1..12 uses positive-definite input matrices and the ordinary 12-column layout.
- n=13/15/16/17/23/24/31/32/33 uses explicitly larger LLVM allocations with the
  same fixed stride. These exercise vector-copy/dot-loop boundaries and
  overlapping logical rows within the allocated object, without claiming the
  original C's subarray indexing beyond 12 is defined.
- RHS/output buffers are disjoint, identical or offset by one double in either
  direction. The scalar oracle preserves forward-copy order and checks changes
  to the shared storage; readonly input attributes do not imply noalias.
- Four defined controls omit an initialized RHS copy store or shift a bulk
  read from double 12 to 11. Every address stays allocated and aligned; no
  uninitialized values are introduced. The unchanged integer control flow
  remains finite, and all four controls verify and fail the memory oracle.

Five pointer-sharing positives cover incoming order, a shared freeze, updates
computed in the header, observed updates and nested cleanup requiring two
rounds. Twelve root/step/property/layout guards stay unchanged. All **22 fixtures
verify**; **150 reduced executions/two controls** check rolling data results and
the escaped updated pointer. The initializer-view checks now verify **33
fixtures**, including preserved shared initializers and dominating definitions.
All twelve previous family witness pairs keep their hashes. Existing scope/
graph/phase/cleanup checks, Ruff and diff checks pass.

```sh
python3 scripts/check_lsr_pointer_congruence.py --llvm-opt "$LLVM_OPT" \
  --output-dir /tmp/lsr-congruence-execution
python3 scripts/review_lsr_pointer_phases.py --case case-00084 \
  --keep-open-witnesses --comparison-dir "$LSR_BASELINE" \
  --output-dir /tmp/lsr-cholesky-review --llvm-opt "$LLVM_OPT"
python3 scripts/check_lsr_cholesky_execution.py \
  --comparison-dir "$LSR_BASELINE" --projected-dir /tmp/lsr-cholesky-review \
  --output-dir /tmp/lsr-cholesky-execution --llvm-opt "$LLVM_OPT"
```

Reports: `/tmp/llparse-lsr-pointer-congruence-review-04/report.json`,
`/tmp/llparse-lsr-pointer-congruence-execution-01/report.json` and
`/tmp/llparse-lsr-cholesky-pointer-execution-03/report.json`.
All 77 open cases were triaged; there are no new complete graph matches under
these rules. Open reviews remain **77**; unexplained counter-reduction cases
fall **9 -> 8**, with Cholesky's remaining formulas tracked separately.
Production remains at 3a429368 and raw counts at 326/15/145. No new Python
correctness defect is established. Next: conditional countdown entry, narrow
counter representations and remaining scalar phase/promises in Cholesky.

## 2026-10-19 — Conditional countdown entries and modular integer views

Cholesky's copy remainder loop enters conditionally. Negating a private
zero-tested countdown before that branch is valid: plain modular subtraction
does not consume poison, and an unused result on the bypass edge has no effect.
Preserve the initializer operand's use count. Only ordinary branch entries
qualify; never insert a read before an invoke/callbr defining the incoming
value. A separate private initializer block can move its plain `sub(0,X)`
before its single predecessor's conditional branch when X is already available.
Require exactly the subtraction and an ordinary branch, with one result user
on the successor PHI edge. Existing forwarding cleanup still checks observable
block uses and PHI associations. Flags, attachments and other effects stay.

For constant-seeded, plain same-header integer recurrences, matching incoming
edges and congruent steps prove `narrow = trunc(wide)` by induction modulo the
narrow width. Both recurrences and their updates must be unflagged and without
attachments. In particular, a promised wide update can poison while the narrow
value remains defined, so it cannot supply the view. Constant seeds exclude
independent undef/freeze choices. Keep every current and updated observer;
insert a truncation after all header PHIs, excluding mandatory EH-pad positions.
The wide update must dominate the backedge, but need not be in the latch itself.
Plain `zext(trunc(X,k))` back to X's width becomes `X & (2**k-1)`. Share masks
only with identical stable inputs and an existing dominating computation.

These diagnostic rules account for Cholesky's two i3 recurrences and conditional
initializer placement. Both projected CFGs now have **68 blocks**. Python has
**80 total/55 counter PHIs**, versus Rust's **82/57**. All memory-operation counts
agree, but their complete graphs still differ, particularly in back substitution
pointer/index phases and reconstructed 32-bit exit values. **Keep the case open**;
this is neither a new production optimization nor a complete parity finding.

Validation:

- 5,008 exhaustive small-width seed/step identities, six recurrence positives
  and seventeen recurrence/cast/dominance guards; thirty fixtures LLVM-verify.
  Four hundred reduced calls check current/updated values, wrapping and early
  stops against an independent integer hash, with two defined failing controls.
- Conditional entry/placement tests retain the previous sign/range/provenance
  checks and add nine property/effect/availability guards. Thirteen fixtures
  verify; 2,056 calls cover all i8 seeds, bypasses, and bypass-only poison/undef
  arguments. Two defined controls detect omitted effects and wrong negation.
- Both new Cholesky witnesses verify and pass the existing 1,680 actual calls
  and four defined controls against the full matrix/vector oracle. Its numeric,
  allocation, alias and FP observation scopes remain as documented above.
- All twelve earlier pointer witness pairs keep their hashes and graph matches.
  Four changed reviewed function pairs still match and pass 17,930 actual calls
  and eighteen controls (Crystal_pow, sturm, fillrand, zeromatrix), retaining
  their documented input/storage scopes. Fresh native promise audits still
  account for test0/list_print_n. Scope/graph/triage checks and Ruff pass.
- All 77 open cases triaged; no additional complete matches. Open count remains
  **77**. Production stays at **3a429368**, raw counts **326/15/145**; no new
  Python correctness bug is established.

Reports: `/tmp/llparse-lsr-cholesky-counter-bits-01/report.json`,
`/tmp/llparse-lsr-cholesky-counter-bits-execution-01/report.json`,
`/tmp/llparse-lsr-counter-bits-execution-03/report.json`,
`/tmp/llparse-lsr-conditional-countdown-execution-02/report.json` and
`/tmp/llparse-lsr-all-open-counter-bits-01/report.json`.
The ledger binds report and executable artifact hashes. Next: the remaining
back substitution pointer/index phases, before reviewing residual promises.

## 2026-10-19 — Hoist safe existing updates for current reads

Cholesky exposed a native cleanup gap. A live counter's update is already
proved equal to another PHI's current value, with a canonical phase and no
stronger poison dependencies. Reuse previously required the update to dominate
every target use in its original position. A plain literal-step scalar integer
update can instead move after the header PHIs, before the earlier read.

Keep the existing equality/definedness proof. Restrict new motion to unflagged,
unattached Add/Sub of a header PHI and literal step. Prove both inputs available
and the proposed point dominating all target instruction uses. Debug/metadata
users conservatively block this new motion. Checked movement verifies all
original source uses and mandatory EH placement, restoring exact layout on
failure. Plain modular arithmetic can speculate unused poison on a bypass
without consuming it. Rebuild the proof after every replacement; dead source
chains and symbolic/stronger-poison candidates remain excluded. Report moved
updates in both ordinary cleanup and the pipeline's late recheck.

This removes **three PHIs and two adds in Cholesky** (raw counter PHIs 57->54,
total PHIs 82->79) and **one PHI in PASS2** (13->12). The reduced regression
fails before the fix. The guarded-source expansion regression now checks its
own stage before this later safe plain-counter cleanup can change the count.
The source-stability and consuming-dominator requirements of expansion remain.

PASS2's whole projected graphs match apart from an original nuw/nsw add.
Its Python counters start at 1 and 9 and both advance by 8. At header visit k,
the latter is the former's next value modulo the integer width. Sharing that
plain update accounts for every affected address, call argument and exit read.
The flagged original add remains in its original block with identical
properties and a subset of its original result use sites, including its exit
comparison. Its operand handle changes, so **the old unchanged-dependency
audit does not qualify**. A separate native snapshot proof compares constant
recurrence start/step/width/header/edge identities and plain offset views.
Normalize only newly inserted, empty, single-predecessor forwarding edges.
Replacement dependencies must be plain constant recurrences; reject opaque,
undef/freeze, promised, attached, changed-phase/step and new-user cases. For
every execution on which the original input is defined, the input bits agree,
so retaining the same original overflow promise introduces no stronger
contract. Preserve flags in witnesses; no new whole-PASS2 runtime claim.

Validation: **85 related Rust/auditor tests** pass under Nix with LLVM checking,
plus Clippy. The current-read execution harness covers **81,920 original/native
calls** across all i8 seeds, signed bounds, wrapping, early exits, header/exit
observations and negative/positive steps; two more calls exercise bypass-only
poison. Updated diagnostic views verify **38 fixtures**, execute **800 calls**
against independent hashes, and reject two defined controls. Native audit
controls cover changed promises/dependencies/users and constant phases, including
sign-boundary wrap and forwarding placement. Ruff and existing triage checks pass.

A **486-case native replay** changes only Cholesky, PASS2 and the already fixed
dbisect; every output LLVM-verifies. Raw counts stay **326/15/145**. Fresh pinned
Python runs for Cholesky/PASS2 reproduce the saved outputs, using the baseline's
saved normalized input form. All twelve earlier pointer witness pairs retain
their hashes. All 77 open cases are retriaged under the new constant-phase
views, with no additional complete match.

Cholesky's fresh raw Rust and both new projections pass the **1,680 memory/FP
checks and four defined controls** under the previously documented scope.
Projected counter PHIs are Python **53** versus Rust **54**; total PHIs 78/79.
Its remaining back substitution pointer/index phases and reconstructed exit
values stay open. The open total stays **77**; PASS2 moves from promise-only
accounting to combined constant-phase/original-promise accounting. No new
Python correctness defect is established. Accurate machine costs remain deferred.

Current-output review supports `--rust-replay`: validate replay context and
verified case identity, preserve frozen baseline hashes, and save current raw
and projected bodies together. Execution reads that explicit snapshot. The
ledger separately marks superseded baseline outputs and binds current reports
and source hashes; historical inventory fields are not overwritten.

Reports: `/tmp/llparse-lsr-hoisted-current-replay-02/report.json`,
`/tmp/llparse-lsr-hoisted-current-review-04/report.json`,
`/tmp/llparse-lsr-hoisted-current-cholesky-execution-02/report.json`,
`/tmp/llparse-lsr-hoisted-current-python-02/report.json`,
`/tmp/llparse-lsr-updated-counter-views-execution-03/report.json` and
`/tmp/llparse-lsr-hoisted-current-promise-regression-01/report.json`.
The final current snapshot has identical source/witness hashes to the snapshot
used by the Cholesky execution report; the ledger records that binding.

## 2026-10-19 — Share integer counters through their observed low bits

Cholesky retained a wide counter initialized with
`zext(trunc(seed,32)-1)` and stepping by -2. Its only observations add another
integer and truncate to i32. Another live, plain wide counter starts at `seed`
and also steps by -2. Their high bits differ, while the first counter equals
the second minus one modulo 2^32 on every header visit, including wrap.

Native cleanup now checks this relation for scalar integer cycles with the
same incoming edges. The target update is private. All other uses must pass
through unflagged, unattached Add/Sub/Mul operations into plain truncations;
use the widest observed truncation. A wide read, shift, freeze, flagged
operation or debug/metadata escape before truncation blocks the rewrite.
Normalize seeds modulo that width through plain additions/subtractions and
casts that preserve those bits; keep other values as exact opaque identities.
Require matching coefficients, congruent literal steps and identical strict
dependency sets. Retain cancelled dependencies: `x-x` can still carry poison.
Seeds must be stable, and borrowed counter updates must be plain. Thus the
replacement cannot introduce poison or correlate independent undef choices.
Insert the full-width source-plus-offset view with the existing checked emitter;
keep source users, all downstream properties and mandatory EH placement.
Rebuild liveness and proofs after each replacement, and never revive a dead
source counter. The proof has no trip-count or no-wrap assumption.

The regression fails before this change. Six positives cover offset zero,
negative steps, equivalent low steps with different upper bits, Add/Sub update
forms and i129 values. Twenty-two guards cover promises, extra/cancelled poison
dependencies, independent seeds, shifts, wider/current/update reads, attachments
and dead sources. Original/native execution checks 6,144 independent rolling
hash scenarios (12,288 calls), including all i8 seeds, wrap and early stops.
An intentionally wrong offset is called on the same 6,144 scenarios; the
in-program detector must catch it. All 88 related Rust/auditor tests, LLVM
checks and Clippy pass.

This removes one more raw Cholesky PHI and three other instructions: counter
PHIs **54->53**, total PHIs **79->78**, instructions **857->853**. Both current
projections have **53 counter/78 total PHIs**, with Python 709 versus Rust 714
instructions. The residual inventory delta is four adds and one extension;
matching counts do not establish that other operands and phases agree.
**The whole case stays open.** Repeated scalar setup and the remaining back
substitution pointer/index phases are next.

The 486-case replay changes only Cholesky since 9fc952b5; all raw outputs verify.
The prior dbisect and PASS2 changes remain, and raw counts stay **326/15/145**.
All fourteen unchanged-dependency promise audits still pass. Current Cholesky
raw/source/projected bodies pass all **1,680 memory/FP calls and four defined
controls** with the previously recorded input/allocation/alias/numeric scope.
Open reviews remain **77**. No new Python correctness defect is established.

Reports: `/tmp/llparse-lsr-low-observed-replay-01/report.json`,
`/tmp/llparse-lsr-low-observed-review-01/report.json`,
`/tmp/llparse-lsr-low-observed-cholesky-execution-01/report.json` and
`/tmp/llparse-lsr-low-observed-promise-regression-01/report.json`.

## 2026-10-19 — Reuse existing dominating arithmetic

Repeated setup such as `zext(n-1)` exposed a native expansion gap: the emitter's
six-instruction local search missed an already available `n-1` in a dominating
block. Creating another Add also prevented reuse of its existing extension.
The emitter now searches the native use list of a nonliteral operand before
emitting plain scalar Add/Sub/Mul/Shl/LShr/UDiv. Require exact ordered operands,
matching result type, no arithmetic promises or metadata, and stable operand
choices. Integer literals compare by their typed bit pattern. The representative
must be available at the actual emission point, including preheader hoisting;
matching at the later requesting instruction alone is insufficient. Share the
existing cast availability/type/layout-order helper. Existing instructions are
neither moved nor weakened. Common poison dependencies stay common, independent
undef/freeze choices cannot match, and a sibling/future definition is unavailable.
Division reuse borrows an already dominating operation without speculating one.

The emitter regression fails before the change and passes afterward. Six opcode
positives, distant values, equivalent literal spelling and cast reuse are checked;
guards cover promises, metadata, unstable arguments, independent choices,
nonmatching calculations, sibling/future definitions and the hoisted point.
All **104 related Rust/auditor tests** pass with LLVM checks enabled, as do
Clippy, Ruff and graph/scope checks. The diagnostic graph projection has an
independently checked dominating plain-arithmetic rule, traversed in dominance
order even when block layout differs. It retains flags/effects and checks typed
literal bits, stable choices, dominance, reciprocal uses and idempotence.

The corpus replay changes **18 functions since 8032a304**, removing **117 raw
instructions** and one Jacobi PHI; all **486 raw outputs LLVM-verify**. Relative
to the frozen comparison, 19 outputs are changed and 467 are byte-identical.
Every changed output is an existing non-order-only ledger case. Raw comparison
counts therefore stay **326 exact / 15 operand-order-only / 145 other**.
These instruction savings alone are not whole-function equivalence evidence.

Cholesky raw instructions drop **853->838**. Its reviewed projections now have
identical complete inventories: **68 blocks, 709 instructions, 53 counter PHIs,
78 total PHIs**, including equal opcode counts. The full graph pairing still
fails: back substitution pointer/index phases and reconstructed exits need
review. **Cholesky stays open.** All **1,680 actual/source/projected memory/FP
calls and four defined controls** pass again under the previously documented
allocation, overlap and numerical scope.

The four changed, previously accounted cases retain full graph matches:
Crystal_pow, map, new_Array2D_double and runTestbench. Fresh execution checks
pass **1,800 Crystal_pow calls/four controls**, **345 allocation calls/two
controls**, and **320 board calls/two controls**. Reduced backward/fixed-trip
checks pass **5,300 calls/two controls**. These retain their prior bounded
execution scopes. Twelve earlier pointer witness pairs and all five dedicated
countdown pairs keep their hashes; the fourteen strict retained-promise audits
pass. The general pointer-family reviewer deliberately does not discharge the
Python-only `nneg` in case-00459; its dedicated nonnegative-range/countdown
review still passes unchanged. This is a checker scope difference.

All **77 formerly open cases** were triaged with current snapshots. One more
case is accounted for: **case-00467, Shootout-C++ wc main**. Python repeats an
unflagged `counter+1` in a successor of the block computing that exact value.
Dominating stable Add sharing plus two checked forwarding-block collapses
permits complete module pairing except for one original Add nuw nsw retained
by Rust. The native audit at original raw block 9 position 1 proves unchanged
identity, properties, operands, recursive dependencies and exact consuming
uses. Both witnesses retain their flags and verify. Stream loads/stores,
indirect calls, switches, lifetime operations and all output operands remain
in the complete pairing. This is combined structural/provenance evidence;
there is **no new whole C++ stream runtime execution claim**. Strict
`graph_matches` remains false; audited `graph_accounted` is true.

Open count is now **76**. No new Python correctness defect is established.
Historical ledger inventories/hashes are preserved; current reviews bind
verified replay snapshots and the fresh execution source hashes. Reports:
`/tmp/llparse-lsr-dominating-binary-replay-01/report.json`,
`/tmp/llparse-lsr-dominating-binary-review-01/report.json`,
`/tmp/llparse-lsr-dominating-binary-open-triage-01/report.json`,
`/tmp/llparse-lsr-dominating-binary-cholesky-execution-01/report.json`,
`/tmp/llparse-lsr-dominating-binary-pow-execution-01/report.json` and
`/tmp/llparse-lsr-dominating-binary-board-execution-01/report.json`.

## 2026-10-19 — Account for Cholesky's affine counter/address views

The first remaining mismatch was an inner-loop matrix pointer plus absolute
integer index in Rust, versus a local index and compensated outer origins in
Python. Equal global counter counts concealed that difference between blocks.
The remaining reads and exits are now covered by an opt-in diagnostic view in
`scripts/lsr_affine_counters.py`; production stays **573c8ac2**.

For plain i64 scalar or integral AS0 byte-pointer cycles with identical natural
entry/latch edges, use a defined local iteration `I=[1,I+1]`. Express every old
current value as `seed+(I-1)*stride` and every old updated value as
`seed+I*stride`, modulo 2^64; pointer expressions retain their original base.
Seeds must be stable and available before the loop. Reject promised/attached
updates, other widths and mandatory EH-pad headers. Both current and update
observers are replaced, including exits, without a trip bound or no-wrap
assumption for these recurrence identities.

At original consuming instructions and PHI edges, expose stable plain wrapping
Add/Sub, constant Mul/valid Shl, and plain byte-GEP association as affine
expressions. Keep promised/attached operations as opaque values. Retain opaque
roots even when their coefficients cancel to zero: `p-p` may still carry poison.
Independent freeze identities stay distinct. Preserve a separate canonical
state update when a consuming original promised Add has the same operands;
this keeps a correspondence without weakening flags or adding consuming sites.

Two inner loops compare `I*8` with `(bound&7)*8`; their entry guards prove the
bound lies in **[1,7]**. Cancel equal powers of two only for a self-loop's EQ/NE
first exit with stable invariant `1 <= bound < 2^64/factor`. The first match is
then `bound`, before either product wraps. Unrestricted modular equality cannot
cancel such a factor: `8*(1+2^61)` also equals 8 modulo 2^64. The shared factor-128
copy-loop test qualifies with bound **[1,134217727]**. Predicates, branch arms,
widths, products, seeds, steps and the complete use/edge scope are checked.

Both complete Cholesky modules now pair except for **two original Add nuw nsw**
instructions at raw Rust block/position **37/6 and 64/0**. The existing native
constant-input audit accepts both: original instruction, unchanged properties
and block, equivalent plain constant recurrence inputs, and a subset of original
consuming use sites. Their strict `inputs_unchanged`, `dependencies_unchanged`
and `uses_equivalent` fields are **false**; that stricter audit is not claimed.
All flags remain in executable witnesses. `graph_matches` is false;
`graph_accounted` is true after the separate provenance checks.

The final diagnostic inventories are equal: **68 blocks, 860 instructions,
38 scalar/63 total PHIs**. These expanded views identify mathematical values;
they are not a proposed production cost choice. Native output remains 838
instructions and 53 scalar/78 total PHIs. Every memory operation, FMA/division,
control edge and exit operand participates in the complete graph check.

All **1,680 actual/source/projected memory/FP calls and four defined controls**
pass under the prior allocation, overlap and numerical scope. The wrong-address
control now changes the first scalar matrix load to its allocated neighboring
cell, so it works independently of address-expression spelling. Reduced checks
pass **37 LLVM-verified fixtures**, **1,315,840 modular recurrence identities**,
**465 bounded first-exit relations**, **6,600 original/projected recurrence/
address/hash/complete-footprint calls**, **524 bounded-test calls** and **three
controls**. Reduced address-wrap checks use pointer-to-integer offsets without
dereferencing those abstract addresses. Guards include unstable seeds, separate
freezes, cancelled poison, source promises/attachments, pointer index widths,
nonintegral address spaces, vectors, variable strides, EH pads and invalid
scaled-test cancellation. Normalization is idempotent on the execution fixtures.
Cleanup, scope, graph matcher and Ruff checks pass.

**Cholesky is accounted for.** All 76 formerly open cases were triaged: four
more have complete graph matches and verified witnesses—ParseInputFile
(case-00186), PSEUDO_BYTE (case-00265), simulator main (case-00316) and strncmpic
(case-00326). They remain **open pending execution/observer review**. Open count
is **75**. Earlier default projection rules and native source/binary hashes are
unchanged; the existing all-486 verification and raw counts **326/15/145** still
apply to production. No new Python correctness defect is established.

Reproduce the new review with `review_lsr_pointer_phases.py --case case-00084
--affine-counters --allow-retained-promises --rust-replay ...` and the existing
comparison, native provenance binary and LLVM options. Reports:
`/tmp/llparse-lsr-affine-cholesky-review-01/report.json`,
`/tmp/llparse-lsr-affine-cholesky-execution-02/report.json`,
`/tmp/llparse-lsr-affine-counters-check-04/report.json` and
`/tmp/llparse-lsr-affine-open-triage-01/report.json`.

## 2026-10-19 — Execute the four remaining affine graph-match leads

The four strict full-module matches found by the affine projection now have
actual/source/projected observer checks. All **207,925 calls** and **twelve
defined negative controls** pass; every generated harness verifies. The input,
raw output and projected witness hashes bind these checks to the saved graph
review. A shared execution helper checks the pinned Python revision and current
snapshot bindings and preserves semantic attribute groups when importing helpers.

| Case | Calls | Observers and scope |
| --- | ---: | --- |
| strncmpic (00326) | 201,940 | Exact signed-byte folded result and all 256 input-storage bytes; three ctype tables, all byte values, embedded zeroes, long prefixes, bound extremes, null bypasses and identical/overlapping slices |
| ParseInputFile (00186) | 355 | Real host file/string/numeric interfaces; 350 normal calls check all 800 IMAGE bytes and every numeric global; five separate missing-file processes check stdout and exit 1 |
| PSEUDO_BYTE (00265) | 4,790 | Actual corpus helpers, real temporary streams and formatted output; complete operand storage, location/guard cells, memory-limit flag and every output byte/length |
| simulator main (00316) | 840 | Real puts/printf with controlled backend interfaces; complete call/IO order, filename/mode arguments, source globals, argv table/string storage, status-controlled debugger calls, return value and stdout |

**strncmpic** uses a controlled 384-entry ctype table whose signed indices are
all allocated. The ctype function returns a constant slot address, respecting
its `memory(none)` contract; the original table loads remain real. Positive
calls encounter a right zero in padded storage, including when the comparison
limit is INT_MAX. Nonpositive limits also receive null input pointers. Two
wrong-reader-byte controls stay within the allocated padding and fail the oracle.
General locale effects, errno and speculative read footprints are not separately
observed.

**ParseInputFile** exercises every parameter name, first/last table entry,
unknown-name sentinel walks, duplicate/order changes, whitespace, blank-line
stops, empty EOF, integer narrowing and finite exact doubles. Observe numeric
globals as bits and preserve all untouched IMAGE tail bytes. Image assignments
retain the source's unconditional removal of the last value byte, including
EOF without LF. Missing-file calls run separately so the real `exit(1)` and
stdout are observed. Both wrong-name-lookup controls fail, and input files stay
byte-identical. Filenames have a slash and tokens fit their stack buffers;
malformed/overlong/no-slash source paths are outside execution. Errno, internal
strtok state and unreturned stack bytes are not independently checked.

**PSEUDO_BYTE** imports the actual corpus `eoln`, `IS_BLANK_OR_TAB`,
`CHAR_TO_DIGIT`, `PRT_NUM` and `CHANGE_LOCATION` bodies with semantic attributes
and helper source hashes. Explicitly bridge the old-style sign-extended i32
byte argument to the real `i8 signext` digit helper. The independent byte model
covers all byte values, invalid prefixes/digits, odd/null/missing/extra quotes,
delimiter errors, signed characters, lengths through 63, location-limit crossing
and preexisting limit flags. Here `eoln` recognizes NUL only; newlines in quoted
character data are actual payload. Four wrong-payload-start/output-byte controls
fail while remaining in allocated storage and the helpers' arithmetic domains.
Location sums/counts fit i32; allocation/filesystem failures, errno and internal
FILE representation are outside the execution claim.

**Simulator main** checks repeated and illegal options, long option prefixes,
file success/failure and multiple LOAD status values. Controlled fopen returns
a fresh malloc allocation, honoring the original `noalias` result; LOAD,
DEBUGGER and fclose observe the same handle and release it on successful
positive runs. A void event observer immediately before each original puts/
printf observes ordering without changing operands, contracts or the variadic
ABI. Backend stubs expose state effects and call arguments rather than running
a full simulator. Padded nonnull filename slots make exhausted and nonpositive
argc paths LLVM-defined; the source continues to initialize/open after printing
its missing-name message. Ordinary C `argv[argc]=NULL` / `fopen(NULL)`, full
backend loading, errno and unreturned stack bytes are outside this runtime
scope. Four wrong-option-mode/omitted-debugger controls fail.

All four cases are now **accounted for**, with their explicit observer scopes.
Open count drops **75->71**. Native production remains **573c8ac2**; neither
projection rules nor native sources changed in this follow-up. Existing all-486
verifier evidence and raw counts **326/15/145** therefore remain applicable.
No new Python correctness defect is established. Reports:
`/tmp/llparse-lsr-affine-strncmpic-execution-01/report.json`,
`/tmp/llparse-lsr-affine-parameter-execution-01/report.json`,
`/tmp/llparse-lsr-affine-pseudo-byte-execution-01/report.json` and
`/tmp/llparse-lsr-affine-simulator-execution-01/report.json`.

Reproduce each with its `scripts/check_lsr_*_execution.py`, using
`--comparison-dir "$LSR_BASELINE" --projected-dir
/tmp/llparse-lsr-affine-open-triage-01 --llvm-opt "$LLVM_OPT" --output-dir ...`.
The assembler helper directory is configurable with `--helper-root`.

## 2026-10-19 — Private test phases and inverse integer offsets

Seven more differences are accounted for by complete graph checks under local
identities. Production and the deferred cost model are unchanged.

| Cases | Remaining identity | Observation |
| --- | --- | --- |
| 00413–00416: two corpus copies each of ADPCM coder/decoder | Python `C=[n+1,C-1]`, compare `C-1`; Rust `D=[n,D-1]`, compare `D` | The comparison is the only ordinary observer of the private counter update |
| 00187: basicmath main | `(X+2)-2 = X` | One integer comparison after the existing affine views |
| 00207: NumberOfBitsNeeded | `(I+1)-1 = I` | Returned bit index; error path remains in the full graph |
| 00377: internet_checksum | `(X-2)+2 = X` | One integer comparison after existing affine/address views |

### Local proof and boundaries

For any scalar width and nonzero modular step `s`, let the original counter
start at `seed-s` and increment by `s`. Its update on iteration `k` is
`seed+k*s`. A counter starting at `seed` has that same current value on iteration
`k`. The predicate, its other operand, branch direction, effects and all other
values stay unchanged. Thus the loops take the same paths, including early
exits and modular wrap; no signed-range or trip-count assumption is needed.

The new opt-in comparison rule accepts only a plain scalar PHI whose sole use
is its plain literal-step update. The update has exactly its backedge use and
one comparison use, and that comparison controls the natural loop's latch
branch. Initialization is a plain literal offset of a stable seed, with offset
plus step zero at the exact width. Flags, attachments, other observations,
independent undef choices and nonmatching predecessors decline the rule.
Shared initialization observers remain intact. A second application is a no-op.

Inverse plain Add/Sub offsets cancel modulo the exact width while retaining
the strict root dependency and any other inner users. Flags or attachments on
either offset operation block this rewrite; a promised root remains in the
graph. All three corpus cancellations are i32.

ADPCM's same-type PHIs have different orderings. Joint operand/user partition
refinement proposes another PHI ordering; the existing complete printed-graph
comparison must still match every value, edge, property and effect. Refinement
does not merge values or establish equality by itself. Preserve independent
freeze identities. Restore valid instruction order after an unsuccessful
serialization check before inspecting CFG edges for this fallback.

### Evidence and scope

All seven module pairs are accounted for. The four ADPCM Add nsw instructions,
basicmath's two Add nuw nsw instructions and checksum's Add nsw instruction are
original instructions with unchanged properties, inputs, dependencies and uses
under fresh native audits. The decoder update's position differs; its block
and those semantic fields remain unchanged. Executable witnesses retain flags.
All fourteen witnesses LLVM-verify. The five previously accounted affine pairs
keep their executable witness hashes.

The shared rule checker passes 30 LLVM fixtures and 164,352 reduced execution
calls. It covers every i8 seed, eight boundary comparison operands, four fuel
limits, all ten integer predicates, wraparound, early exits, inverse-offset
returns and shared inner stores. Two defined, bounded wrong-phase controls
fail. Fixtures also check arbitrary width, flags, metadata, independent choices,
extra users, shared initializers, retained poison roots and idempotence.
Graph matcher checks accept twelve reordered cyclic graphs and reject nine
changed associations, properties, effects or choices. Existing graph/promise
scope and cleanup checks pass.

These are complete structural/local-proof dispositions with representative
reduced family execution. They add no bespoke whole-ADPCM, FFT or basicmath
application execution claim. Such a harness is needed when a concrete semantic
risk survives the graph and local proofs, rather than for each corpus copy of
the same proved identity. All 71 previously open cases were checked; only these
seven gained a disposition. **64 remain open**. The production binary/source,
existing all-486 LLVM verification and raw comparison counts 326/15/145 stay
unchanged. No new Python correctness defect was found.

Reports: `/tmp/llparse-lsr-private-counter-check-04/report.json`,
`/tmp/llparse-lsr-private-phase-regression-01/report.json`,
`/tmp/llparse-lsr-inverse-integer-review-01/report.json` and
`/tmp/llparse-lsr-private-test-phase-open-triage-01/report.json`.

Reproduce the reduced checks with `scripts/check_lsr_counter_phases.py
--llvm-opt "$LLVM_OPT" --output-dir ...`. The seven selected cases use
`scripts/review_lsr_pointer_phases.py --affine-counters
--allow-retained-promises` with the recorded replay and provenance binary.

## 2026-10-19 — Fixed first-exit formulas

Seven cases now have complete strict graph matches after normalizing constant
arithmetic in their header exit comparisons:

| Cases | Function | Python/Rust comparison coefficients | First matching header visit |
| --- | --- | --- | ---: |
| 00086 | init | 12 / 96 | 12 |
| 00286 | getmove | 19 / 19 | 19 |
| 00356, 00362 | glibc_compat_srand | 5 / 20 | 62 |
| 00360 | initialize | 10 / 40 | 50 |
| 00365, 00366 | new_Random_seed, new_Random | 2 / 8 | 9 |

These coefficients refer to a plain canonical iteration counter `I=[1,I+1]`
after the existing affine views. For a width `w`, write the complete comparison
as `a*I == d (mod 2^w)`. With `g=gcd(a,2^w)`, a solution exists only if `g`
divides `d`. Its residue is `(d/g)*inverse(a/g) mod (2^w/g)`; choose the first
positive representative `T`, using the period itself for residue zero.

Before the first match, the loop visits `I=1,2,...,T`, so comparing `I` with
`T mod 2^w` takes the same exits. This also handles a full-period wrap. The
predicates may disagree after `T`, but the equality branch must leave the loop
there. The comparison has no other user. Other early exits and all other
counter observations remain unchanged. A separate latch may perform additional
work only on continuing iterations, as in the random constructors; the header
branch decides identically whether that work runs.

The opt-in rule requires a natural loop, a unique entry/backedge pair, a plain
constant-one counter seed/update, and an EQ/NE header branch that exits on
equality. It expands only same-width plain Add/Sub, constant linear Mul and
valid constant Shl over that defined counter and constants. Opaque dependencies,
promises, metadata, nonlinear products and no-solution congruences decline.
Other observers keep their arithmetic; constant/scaled address values are not
rewritten merely because the exit uses a different view. Thus no ordinary
cancellation of a wrapping even scale is assumed.

Twenty-four guard/shape fixtures LLVM-verify. An independent enumeration checks
86,870 congruences for all nonzero coefficients and deltas through i8. The 672
original/projected reduced calls check odd/even/negative scales, full-period
wrap, self loops, separate latches, early exits, return counts and an independent
stored value. Two defined wrong-exit controls return status one. Existing phase,
inverse-offset, graph association and promise-scope checks continue to pass.

All seven complete module graphs match with every property and effect retained;
there are no differing promises to audit. All fourteen executable witnesses
LLVM-verify. Rechecking the twelve previously accounted affine pairs preserves
their complete dispositions and executable witness hashes. All 64 formerly
open cases were checked; only these seven gain a disposition. **57 remain
open**. These are family-proof and reduced-execution dispositions, with no new
whole-application or machine-cost claim. Native production remains `573c8ac2`;
the existing all-486 verification and raw 326/15/145 counts are unchanged.
No new Python correctness defect was found.

Reports: `/tmp/llparse-lsr-fixed-iteration-open-triage-02/report.json`,
`/tmp/llparse-lsr-fixed-iteration-check-04/report.json` and
`/tmp/llparse-lsr-fixed-iteration-regression-01/report.json`.

## 2026-10-19 — Single-read phases and the GEP preparation audit

Three more complete projected graphs pair apart from retained original Add nsw:

| Case | Function/source | Explanation |
| --- | --- | --- |
| 00013 | sphereflake main | Private i32 decrement test; Python's seed-plus-one/update view equals Rust's current view |
| 00152 | qbsort main | Same private phase with a samesign unsigned comparison; remove the newly empty Python setup block |
| 00258 | assembler main | Plain `(I-1)+1` at a comparison equals the original current value |

### Single reads and comparison properties

Retiming a private counter translates the initializer through a modular
bijection. When that initializer has exactly its one PHI-edge use, an opaque
seed does not need to be shared, cloned or evaluated anew. Its strict poison
dependency remains. Shared unstable initializers still decline; their other
observers would require an additional choice argument. Likewise, inverse plain
offset cancellation accepts an unstable root only for a single outer read,
retaining any other inner observers and the strict root dependency. It does not
erase promises/attachments on either arithmetic operation.

The old update read and the retimed current read have identical bits each
iteration, so an existing ICmp samesign promise has the same domain. Preserve
that flag, predicate and other operand; do not infer a new sign/range promise.
Other unsupported flags or attachments still decline this rule.

### Distinguish original dependencies from prepared dependencies

The native audit previously checked every transitive dependency against the
unmodified input graph. These three Add instructions kept their identities,
properties, direct inputs and consuming use sites, but typed GEPs beneath their
seeds had undergone the driver's ordinary scalar-GEP preparation. The strict
dependency field therefore correctly reported false.

Keep that field false. A separate native snapshot after the initial GEP step
reports `dependencies_after_gep_lowering_unchanged`. Accept this route only with
the original instruction, original properties, unchanged direct inputs and
equivalent original consuming uses. Later address, PHI or other dependency
changes remain rejected. The original snapshot is retained for every existing
field, and loop-free diagnostic runs continue to skip GEP preparation as the
production driver does. The three original Add nsw operations also keep their
blocks and positions. No executable promise is stripped.

Ten native diagnostic tests pass, including LLVM-valid wrong load addresses and
PHI inputs after preparation. The Python scope checker requires every field of
the prepared audit and rejects lost identity, properties, inputs, uses or
prepared dependencies. Fresh diagnostics reproduce the saved raw Rust output
for all 22 selected functions, so the extra snapshot does not alter production
output in these checks.

### Execution and remaining scope

Thirty-nine LLVM fixtures and 172,544 reduced phase/inverse executions pass.
The executions cover all defined i8 seeds without a noundef requirement and
same-sign unsigned comparisons in their defined domain. Fixtures separately
check opaque volatile loads, undef/poison roots, shared-read rejection and flag
preservation; undefined paths are not executed. Both defined wrong-phase
controls return status one. Fixed-exit checks continue to pass all 24 fixtures,
86,870 congruences, 672 calls and two controls.

All six new executable witnesses LLVM-verify. All 19 previously accounted
affine pairs retain their full dispositions; 18 keep their witness hashes.
The final phase cleanup removes four empty forwarding blocks per Cholesky
witness, so its existing actual/source/projected checker was rerun against the
new witnesses: all 1,680 calls and four defined controls pass within the prior
allocation/alias/FP scope. Graph, promise-scope, cleanup, Ruff and Clippy pass.

All 57 formerly open cases were checked; only these three gain a disposition.
**54 remain open**, including five integer-phase leads: Q_do_exact,
G_do_miller, TreeCCParse, nodeListPrettyPrint and yylex. No new whole-sphereflake,
qbsort or assembler application execution is claimed. Production stays at
`573c8ac2`, costs stay deferred, and existing all-486 verification/raw counts
326/15/145 remain unchanged. No new Python correctness defect was found.

Reports: `/tmp/llparse-lsr-private-seed-open-triage-02/report.json`,
`/tmp/llparse-lsr-single-seed-check-02/report.json`,
`/tmp/llparse-lsr-single-seed-regression-01/report.json` and
`/tmp/llparse-lsr-single-seed-cholesky-execution-01/report.json`.

## 2026-10-19 — Private unit-counter tests and update placement

Two integer-phase cases are now accounted for with the opt-in
`--affine-counters --integer-counters` comparison profile:

| Case | Function | Difference accounted for |
| --- | --- | --- |
| 00074 | TreeCCParse | Move one plain Python literal-step update to its loop header; native keeps the original Add nuw nsw there |
| 00111 | nodeListPrettyPrint | Normalize a private inner count-down/count-up equality; pair outer updates with their retained original Add nsw |

### Private comparison rule

For unit stride `s=+1` or `-1`, seed `S`, bound `B`, and header visit `k`
starting at one, the current counter is `S+(k-1)*s` and its update is
`S+k*s`, modulo the exact width. Equality with `B` therefore agrees with
`k == s*(B-S)+phase`, where phase is one for a current read and zero for an
updated read. A zero-based increasing PHI supplies `k` through its update.
The identity includes wraparound and the full-period zero distance.

Require stable invariant `S`/`B`, plain updates, an EQ/NE exit comparison with
one branch user and no other counter observation. Keep every strict seed/bound
dependency in the distance. Additional stored, returned or passed values make
the rule decline: Q_do_exact and yylex still require observed-phase review.
Ordered tests, comparison promises/attachments and nonunit steps also decline.
The comparison's block must dominate the unique latch, so its new plain update
supplies all backedges. Early exits before this comparison remain unchanged.

For nodeListPrettyPrint, the original inner Rust counter starts at `N-1`, steps
by -1 and tests its current value against zero. Its normalized bound is
`(N-1)+1=N`, matching Python's zero-based increasing counter/update test.
The existing empty-forwarder rule removes the now-unused setup block.
Other values, printf arguments, pointer traversal and exits remain in the full
graph comparison.

### Existing update placement

Literal-step scalar Add/Sub updates can move after their header's PHIs when
the loop is natural and the PHI has stable choices. Operands remain available,
all flags and consumers stay unchanged, and every old use remains dominated.
No new consumer can read a result on a bypass. Overflow promises can produce
unused poison when computed earlier, which introduces no immediate UB. Guard
tests reject division/shift motion, unstable choices, metadata and EH pads.
The update prefix follows PHI order and is idempotent.

This accounts for TreeCCParse's later-block Python update versus its native
header update. It also aligns the private printer's updates. No production
instruction or target cost changes. Both differing original overflow
instructions retain their identities, properties, direct inputs, dependencies
and use sites under strict native audits; flags remain in all four witnesses.

### Matcher and validation

The matcher previously constructed ready-instruction keys before normalizing
EQ/NE operand order. Final-only normalization could therefore reject a reversed
equality before reaching the complete-graph check. Normalize symmetric operands
once their local values have paired names, preserving flags and all other
properties. New tests accept EQ/NE swaps, including unchanged samesign flags,
and reject ordered swaps and changed promises. Full incoming-edge/effect/value
checks remain mandatory.

All 28 fixtures LLVM-verify. Reduced execution passes 65,536 private-unit calls
covering every i8 seed, eight bounds, both unit strides, current/update reads,
early exits and full-period wrap. Another 288 calls exercise nsw/nuw update
motion with a defined exit immediately before overflow: newly computed poison
must remain unused. Two defined wrong-result/wrong-seed controls return failure.
Fixtures check observed counters, unstable choices, metadata, unsupported flags,
opcodes, EH pads and idempotence. Existing phase/fixed-exit, graph/scope and
Ruff checks pass. All four new witnesses verify, and all 22 default regression
pairs retain their executable witness hashes and complete dispositions.

All 54 formerly open cases were checked; only these two gain a disposition.
**52 remain open**, including Q_do_exact, G_do_miller and yylex. These are shared
local-proof/graph dispositions with representative reduced execution; no new
whole-parser/printer application execution is claimed. Native production stays
at `573c8ac2`; its existing all-486 verifier evidence and raw 326/15/145 counts
remain unchanged. No new Python correctness defect was found.

Reports: `/tmp/llparse-lsr-unit-counter-open-triage-02/report.json`,
`/tmp/llparse-lsr-unit-counter-check-04/report.json`,
`/tmp/llparse-lsr-unit-counter-previous-check-01/report.json` and
`/tmp/llparse-lsr-unit-counter-default-regression-01/report.json`.

## 2026-10-19 — Stored phases, locally defined arithmetic and exit PHIs

Two more integer-family differences are accounted for:

- **case-00340, yylex:** Python stores the current counter beginning at seed+1;
  Rust stores the update beginning at seed. A narrow shared rule retimes
  `[seed+s,C+s], store C` to `[seed,D+s], store D+s`. Require exactly the store
  and plain update as current-value consumers, exactly the PHI backedge as the
  old update's consumer, and a single unconditional latch. The same store,
  address, ordering and volatile/atomic properties remain. An unstable seed's
  offset has exactly one initialization read. Twenty fixtures and 69,120
  original/projected calls check all i8 seeds, five strides, nine lengths,
  three alias modes and the entire storage footprint; two defined controls
  fail. Its remaining original Add nsw passes the strict native audit.
- **case-00068, G_do_miller:** Python's scan misses two existing adds because
  newly allocated constants with identical values have different identities
  (PY-027). The PHI values are already explicitly passed as noundef arguments
  in the sole predecessor. That proves these exact instances stable in the
  direct successor, allowing local exact plain scalar arithmetic sharing.
  It does not make the opaque initial load globally stable. All calls and
  contracts remain. Guard fixtures reject missing contracts, a different
  value, returns_twice witnesses, extra predecessors, promises, attachments,
  independent choices and changed literals.

G_do_miller also needs a separate native audit of exit preparation: a
three-input original exit PHI is factored through new PHIs. Expand only new
plain PHI/unconditional-branch blocks, require each used carrier result to
have one consumer, and compare every leaf value on its original predecessor
edge. Preserve original PHI properties and parent. Map result uses through
the same fully checked transport. Dependencies and uses that fail the strict
checks still report false; the new fields describe this separate proof.
Twelve native tests pass, including changed values, added consumers and
extra operations that must fail transport. Clippy and graph/scope checks pass.

All four executable witnesses retain their flags and LLVM-verify. No new
whole-application execution is claimed. All 52 formerly open cases were
checked; only these two gain dispositions, leaving **50 open**. Q_do_exact
remains the integer-phase lead. The two previously reviewed integer-family
pairs retain their witness hashes. Production stays at `573c8ac2`, with the
previous all-486 verifier evidence and raw 326/15/145 counts unchanged; target
costs remain deferred.

Reports: `/tmp/llparse-lsr-stored-and-call-open-triage-01/report.json`,
`/tmp/llparse-lsr-stored-phase-check-01/report.json`,
`/tmp/llparse-lsr-stored-and-call-previous-01/report.json` and
`/tmp/llparse-lsr-reference-literal-scan-01.json`.

## 2026-10-19 — Exact-width scalar phases and full modular equality forms

Account for four cases using a shared opt-in `--scalar-affine-views` profile:

| Case | Function | Explanation |
| --- | --- | --- |
| 00065 | Q_do_exact | Two stored-current phases become exact unit-iteration views; both compensated equality exits match. Keep the nonunit original Add nsw recurrence and audit it strictly. |
| 00284 | count | Native counter sharing removes three PHIs; every address observation and affine equality still matches. |
| 00292 | suicide | Shared address/counter origins and equality spellings yield the same full graph. |
| 00376 | update_crc | Exact-width arithmetic association and stable sharing explain the difference; no missing CRC transform is established. |

The existing affine helpers now take an explicit scalar width. Each width has
its own modular iteration: a wrapping narrow counter is never promoted into
a wider recurrence. Current and updated views cover every original use,
including stores, calls, PHI edges and early exits. Seeds remain stable and
available before the loop. The new profile chooses unit phases and leaves
nonunit update state intact, retaining promised operations as opaque values.
Restore stable counter update placement after rebuilding observations.

Plain scalar EQ/NE comparisons use the entire modular difference against
zero, with a deterministic choice of sign. This is subtraction/negation in
the exact ring, not division by a coefficient. Keep zero-coefficient opaque
terms as strict multiplications by zero, so canceled poison still propagates.
No ordered or samesign comparison promise is canceled. An ablation confirms
that Q_do_exact/count/suicide need the equality rule, while update_crc also
pairs with that rule disabled.

Twenty-two fixtures LLVM-verify at i1/i8/i17/i32/i64/i129 and check missing
stability, promises, metadata and canceled poison dependencies. **147,456
original/projected reduced calls** cover all i8 seeds, both unit directions,
EQ/NE, unit and noninvertible even coefficients, four bound offsets and nine
caps including zero and full wrap. Check every byte of the storage and the
returned count; two defined mutations fail. Existing 64-bit checks still pass
37 fixtures, 1,315,840 modular identities, 465 exit laws, 6,600 recurrence calls,
524 scaled-test calls and three controls.

All eight new executable witnesses retain their flags and LLVM-verify. The
differing Q_do_exact Add nsw has unchanged original identity, properties,
direct inputs, dependencies and consuming use sites. No new whole-application
execution is claimed. All 50 open cases were checked; **46 remain open**.
The 22 prior default and four prior integer-profile witness pairs retain their
hashes under their original profiles. Keep those profiles separate: more
normalization can expose a plain/promised recurrence boundary asymmetrically.
Production remains `573c8ac2`, costs are unchanged, and raw comparison counts
remain 326/15/145 with existing all-486 verifier evidence. No new Python bug.

Reports: `/tmp/llparse-lsr-scalar-affine-open-triage-02/report.json`,
`/tmp/llparse-lsr-scalar-affine-check-05/report.json`,
`/tmp/llparse-lsr-scalar-affine-64-regression-01/report.json`,
`/tmp/llparse-lsr-scalar-affine-default-regression-01/report.json`,
`/tmp/llparse-lsr-scalar-affine-integer-regression-02/report.json` and
`/tmp/llparse-lsr-scalar-affine-ablation-01.json`.

## 2026-10-19 — Single-use byte addresses with opaque bases

Account for **BubbleSort (00153)** and benchmark **main functions 00353, 00358
and 00359**. Their complete graphs match after associating plain byte-GEP
chains in one block. For `(base+X)+Y`, require the inner pointer's only use to
be the outer base and require stable offsets. Combine offsets in i64 modulo
2^64, keep the outer instruction and every observer, and erase the now-unused
inner. Both GEPs must have no promises/metadata, with integral AS0 pointers
and 64-bit pointer/index sizes. Keep the same allocation root; do not introduce
pointer/integer casts or a global stable-value assumption about the base.

This addresses an opaque pointer loaded or returned before a loop without
duplicating its choices: the original and replacement chain each read it once
at the same block execution. Shared intermediate pointers, different blocks,
freeze barriers, unstable offsets, alternate layouts and nonintegral address
spaces decline. No memory operation or ordering changes. The scalar-affine
profile then canonicalizes only the stable offset arithmetic. Association
counts are Python/Rust **3/1, 33/34, 0/3 and 0/2** respectively.

Twenty-three fixtures LLVM-verify, including retained promised offset producers
and structural undef/poison bases. **2,304 original/projected reduced calls**
check returned and stored pointer bits over full-width address/offset boundaries,
both output guards and the unchanged volatile-loaded base slot. The formed
addresses are never dereferenced. Two defined offset/base mutations fail.
The allocation-root argument is structural; numeric execution alone does not
establish pointer provenance or whole-application equivalence.

All eight executable case witnesses retain their flags/effects and LLVM-verify.
The previous four scalar-affine witness pairs keep their hashes. All 46 open
cases were checked; **42 remain open**. Production remains `573c8ac2`, with
existing all-486 verifier evidence and raw 326/15/145 counts; costs are unchanged.
No new Python bug or whole-application execution claim.

Remaining leads include mkmatrix's shared cross-block pointer bases and pcmp's
observed pointer phase/retained arithmetic. Several allocation declarations
already guarantee noundef returns, which the diagnostic stability helper
currently treats as opaque; investigate that contract boundary next.

Reports: `/tmp/llparse-lsr-single-use-gep-open-triage-01/report.json`,
`/tmp/llparse-lsr-single-use-gep-check-01/report.json` and
`/tmp/llparse-lsr-single-use-gep-scalar-regression-01/report.json`.

## 2026-10-19 — Explicit noundef returns unlock existing address views

Account for **mkmatrix (00474)**. Its malloc declaration explicitly guarantees
a noundef return, while the comparison helper previously treated every general
call result as opaque. Recognize noundef on the call's return or its direct
Function callee's return. This proves each particular returned SSA instance
defined; it never makes the call pure, moves it or equates separate calls.
Indirect calls need an explicit call-site return contract. Keep arguments,
return contracts, call attributes/bundles and effects intact.

Existing affine pointer/counter views can then cover mkmatrix's allocation
bases across its vector and scalar inner loops. The complete graphs match
with every flag and effect retained, and both executable witnesses LLVM-verify.
This is a diagnostic contract gap; native production is unchanged.

The checker now verifies **31 LLVM fixtures**. Reject argument-only noundef,
nonnull/noalias-only returns, and a string attribute named noundef. Cleanup
guards keep two distinct call-result computations distinct and retain an
unused effectful third call. **6,912 original/projected pointer-bit calls**
cover the opaque loaded base and both return-contract locations, full-width
modular boundaries, stored/returned pointers, guard cells, the original slot
and exact counts from a side-effecting producer. Addresses are not dereferenced;
no new mkmatrix/application execution is claimed. Two defined mutations fail.

All 42 open cases were checked; only mkmatrix gains a disposition, leaving
**41 open**. All **34** selected earlier pairs remain accounted. Twenty-nine
retain witness hashes; case 00013, 00365, 00366, 00358 and 00359 gain additional
sharing/views from their existing contracts. Their old witness hashes are not
claimed unchanged. These are shared-contract/local-rule proofs, with the
representative producer-count execution above. Production stays `573c8ac2`,
costs stay deferred, and existing all-486 verification/raw 326/15/145 counts
remain unchanged. No new Python bug.

Reports: `/tmp/llparse-lsr-noundef-return-open-triage-01/report.json`,
`/tmp/llparse-lsr-noundef-return-check-02/report.json` and
`/tmp/llparse-lsr-noundef-return-regression-{default,integer,scalar}-01/report.json`.

## 2026-10-19 — Bounded setup promises and a private pointer-load phase

Account for **pcmp (00149)** with an explicit `--range-views` comparison model.
Its zext i16 setup operands lie in 0..65,535. Multiplication/shift by two lies
in 0..131,070; adding eight lies in 8..131,078. All fit both signed and unsigned
i64. Prove these facts without assuming overflow flags or branch/range metadata.
Three Python and one Rust setup operations qualify; poison inputs still
propagate through the strict operations. The executable files retain the
promises. Only separate `python-model.ll`/`rust-model.ll` files discharge the
proved bits, with source positions, flags and input/result intervals recorded.

Literal shift/multiply forms preserve their exact flag domain and one input
read, even for unstable choices. The nsw sign-bit factor is excluded: signed
multiplication then sees a negative coefficient and has a different domain.
The pointer difference is `[start,C+s], load(C+s)` versus
`[start+s,D+s], load(D)`. Require one update use of the current pointer, exactly
the backedge and one load as update users, and a private plain constant-offset
initializer on the original entry. Adjust that initializer in place, keeping
its single opaque seed read, allocation root and every load property/observer.
No general stability or new source reuse follows from this phase translation.

The **complete model graphs match**. Their executable witnesses still have
different promise spellings; they are not claimed strictly equal. Both model
and executable pairs LLVM-verify. Earlier native provenance remains mandatory
for any residual promise difference not covered by these range proofs.

Checks pass **13,324** reduced-width bit/poison-domain laws and **6,896** actual
defined arithmetic calls; **32 shift, 13 range and 13 pointer fixtures** verify.
**1,440** reduced pointer-stream calls check every input byte and trace cell,
rolling return hashes, both directions and empty loops. Four defined bypass
calls with undef/poison initial pointers perform no invalid accesses; other
undef/poison checks are structural. One defined wrong-origin mutation fails.
This is shared-rule proof/execution, without new corpus pcmp execution.

All 41 open cases were checked; only pcmp gains a disposition, leaving **40**.
Five selected earlier default/integer/scalar witness pairs retain hashes.
Native production remains `573c8ac2`, with existing all-486 verification and
raw 326/15/145 counts unchanged. Costs remain deferred; no new Python bug.

Reports: `/tmp/llparse-lsr-pcmp-range-focused-02/report.json`,
`/tmp/llparse-lsr-range-views-open-triage-01/report.json`,
`/tmp/llparse-lsr-range-view-check-03/report.json` and
`/tmp/llparse-lsr-range-views-regression-{default,integer,scalar}-01/report.json`.

## 2026-10-19 — Trace the Viterbi destination-counter choice

The extra PHI in **dec_viterbi_F (00082)** belongs to original header bb39
(reviewed output block 42). Both pipelines reproduce their saved canonical
outputs exactly under common trace names. A temporary read-only native probe
records the actual candidates and selection before expansion; it also leaves
output unchanged. The probe was removed and the ordinary binary rebuilt.

The relevant address formulas are generated on both sides. For destination
uses 1/3 and memcpy argument uses 9/10, Python keeps the native alternatives
through dedicated-register and same-scale filtering, then removes them in
`_narrow_by_picking_winner_regs`. That stage restricts a large candidate space
to a prevalent shared register before solving. Native search currently keeps
the larger inventory; it has not missed these candidates or failed to expand
the selected recipes.

With n denoting the invariant half-length, P the destination base and k the
iteration, the symbolic destination roles are:

| | Python | Native |
| --- | --- | --- |
| Counter state | C=P+144k | A=P+1+144k; B=P+1+144n+144k |
| Stores | C; C+144n | A-1; B-1 |
| memcpy destinations | C+1; C+144n+1 | A; B |

This explains address roles at the recurrence level. It is not a new
whole-function equivalence/definedness proof; the case remains open.

| Rating | Estimated instructions | Symbolic registers | Recurrences | Base additions |
| --- | ---: | ---: | ---: | ---: |
| Python's selected solution | 8 | 9 | 4 | 4 |
| Native recipe set, rated by Python | 6 | 9 | 5 | 1 |
| Native provisional rating | 6 | 9 | 5 | 1 |

The counterfactual calls Python's actual `_rate_formula` on copies of its
generated recipes. Its scorer prefers the native estimate; this is not proof
that disabling one pruning stage alone would select that solution. Two other
address spellings in the complete native set are removed by earlier Python
dedicated filtering. No measured machine-performance claim follows.

Therefore an extra PHI alone does not identify a missing optimization, and
forcing this count to match would discard an alternative with a lower
instruction estimate under the reference's own scorer. Leave cost weights
unchanged. Future candidate-pruning work should be justified by search/runtime
or target-quality evidence rather than exact PHI counts. The function's other
formulas/observations remain unreviewed; **40 cases remain open**.

Evidence: `/tmp/llparse-lsr-viterbi-trace-01/summary.json`,
`python-plans.json`, `native-plans.txt` and `pruning-counterfactual.json` in the
same directory. Named inputs, pre-expansion snapshots and both exact outputs
are retained with hashes, along with the temporary instrumented/restored source.
No production transformation, cost or Python source changed.
