# Loop strength reduction

What LLVM's loop strength reduction (LSR) does, how far
`llvm_transform/induction.py` covers it, and the plan to reach the same
capability. The document is the
roadmap for that work; it is judged by the code LLVM would produce for the
same loop and by execution tests, not by benchmark numbers.

## Where LSR sits

`llc` runs `LoopStrengthReducePass` on LLVM IR, right before CodeGenPrepare
and instruction selection; `opt -O2` never does. It is the last loop
transformation, and the only one that knows the target: which addresses the
machine folds, what a scaled index costs, which immediates an `add` or `cmp`
takes, how many registers there are. The IR we receive is what `llc` receives,
so LSR is the one loop pass that a replacement for `llc` has to reproduce;
`IndVarSimplify`, loop rotation and LFTR already ran in `opt`.

The active compiler runs `x86_strength_reduce()` on LLVM IR before `llvm2mir`,
in both `cg_test.py` and `x86/isel/lowering.py`. It expands scalar GEPs in functions
with loops, then invokes `strength_reduce()` with `X86StrengthReductionPolicy`.
Addresses are then plain `PtrAdd` chains. Vector-result GEPs stay for MIR
vector legalization. The LLVM pass participates in printing and stop points.

The transformations live in `llvm_transform/`: the pass and its uses
(`strength_reduction.py`), formulas, costs and the policy interface
(`lsr_formula.py`), the expander (`lsr_expand.py`), LoopSimplify and LCSSA
(`loop_simplify.py`), and the fixed rewrites used without a policy
(`induction.py`). The recurrence analysis stays an analysis, in
`llvm_analysis/recurrence.py` beside the loops of a function
(`llvm_analysis/loops.py`): it describes values and changes nothing, like
ScalarEvolution, which LLVM keeps in Analysis though LSR is its main user
here. The x86 answers and the pass that runs it are target code, in
`x86/strength_reduction.py`.

Keeping this on LLVM IR preserves the existing recurrence analysis, LoopSimplify
and LCSSA transformations, and expression expansion. A MIR port would need to
replace phi handling with block arguments and explicit edge operands throughout
those components. The target cost policy and formula search can be reused; this
is a separate migration from the local generic MIR rewrite framework.

LoopSimplify preserves the caller's predecessor order when it redirects edges
through a preheader, latch or dedicated exit. Rewiring appends uses to the new
block, and LCSSA takes phi incoming order from that use list. Iterating an
identity-hashed set at this boundary would let object addresses choose the
order of later phi rewrites and critical-edge splits. Ordered deduplication
keeps parallel edges from processing a predecessor more than once.

## What LLVM's LSR consists of

`llvm/lib/Transforms/Scalar/LoopStrengthReduce.cpp` is 7300 lines, and it
leans on ScalarEvolution (16000 lines) and SCEVExpander (2500). By
component, in the order `LSRInstance` runs them:

1. **Analysis.** SCEV describes every integer and pointer value of the loop as
   an expression over loop-invariant values and add recurrences
   `{start,+,step}<loop>`. `IVUsers` collects the *interesting* uses: an
   instruction that is an add recurrence of the loop, used by something that
   is not. It records per use whether the use should read the value after the
   increment (post-increment, `IVUseShouldUsePostIncValue`).
2. **Exit test preparation.** `OptimizeShadowIV` gives an `sitofp`/`uitofp` of
   a counter its own floating-point counter. `OptimizeMax` removes the `smax`
   that loop rotation put into a trip count, turning the exit test into a
   signed compare. `OptimizeLoopTermCond` makes the exit test a
   post-increment use of the counter, so the old and the new value are not
   live together, and moves the compare next to the branch.
3. **Uses.** Each interesting use becomes an `LSRFixup` in an `LSRUse` of one
   of four kinds: *Address* (the pointer operand of a load or store, where the
   target folds part of the expression), *ICmpZero* (an equality compare
   against an invariant, which LSR rewrites as `N - S == 0` so that any
   formula for `N - S` will do), *Basic* (anything else, needing the value in
   a register) and *Special* (a use outside the loop and similar, where
   nothing is foldable). Fixups whose expressions differ only by a constant
   share one use with an offset range.
4. **Formulas.** A formula computes a use as
   `BaseGV + BaseOffset + sum(BaseRegs) + Scale * ScaledReg + UnfoldedOffset`,
   where each register is a SCEV: an invariant or an add recurrence. The
   initial formula is the use's own expression. The generators then derive
   alternatives: `GenerateReassociations` (split a register into its addends),
   `GenerateCombinations` (merge registers), `GenerateSymbolicOffsets` and
   `GenerateConstantOffsets` (pull a global or constant out into the
   immediate), `GenerateICmpZeroScales` (scale an ICmpZero use),
   `GenerateScales` (use a register with a stride factor as the scaled
   register), `GenerateTruncates` (a wider register for a narrower use) and
   `GenerateCrossUseConstantOffsets` (registers that differ by a constant
   across uses). Every candidate has to pass `isLegalUse()`, the target's
   addressing and immediate rules.
5. **Search space narrowing.** Formula counts multiply across uses. Above a
   complexity limit (`ComplexityLimit`, 65535 combinations) a series of
   heuristics cuts formulas: those that do not fit the use's offset range,
   those that need more registers than an equivalent one, those that a
   reuse-friendly alternative dominates, and finally a greedy choice of the
   most used register (`NarrowSearchSpaceByPickingWinnerRegs`) or, with
   `-lsr-exp-narrow`, a scoring by expected register count.
6. **Cost model and solver.** `Cost` counts instructions, registers, add
   recurrences, IV multiplications, base adds, immediate cost, setup cost and
   scale cost; `RateFormula()` fills it in for a candidate against the
   registers already chosen. The target compares two costs; x86 counts
   instructions first (`X86TTIImpl::isLSRCostLess`). `SolveRecurse()` is a
   depth-first search over uses, trying every formula of the current use and
   pruning when the cost exceeds the best complete solution. The result is
   compared with the unmodified loop (`BaselineCost`), and LSR leaves the loop
   alone if it would not gain.
7. **IV chains.** `CollectChains()` finds users of one counter that are
   related by increments within an iteration (`p[i]`, `p[i+1]`, `p[i+2]`),
   and `GenerateIVChain()` computes each from the previous one instead of
   from the counter. It runs where the target says the number of registers
   dominates the cost (`isNumRegsMajorCostOfLSR()`), the default that x86
   keeps. Chains are generated after the fixups are rewritten, and the
   links go from the head's operand as rewriting left it: where the head
   is itself a fixup, that is its expansion from the solution's registers,
   and the original counter, read by nothing else, dies. Where it is not,
   a head that may be poison where its description is not, such as a
   `mul nsw` that wraps, gives no chain where a value the links replace is
   not poison there too: its links keep their operands
   (test/x86/loops/lsr_chain_poison.ll). A counter whose own increment has
   `nsw` still heads the chain of `add nsw` users, which are poison
   wherever it is (lsr_chain_poison_kept.ll). Our port finds
   the head's operand before rewriting, since `describe()` knows nothing
   of the expansion, and rewriting records the expansion that replaced it.
   A comparison against zero records none: its rewriting splits the
   formula over both sides, and the side where the counter was may then
   hold an invariant. LLVM looks for the operand whose SCEV is still the
   head's expression; ours keeps the original counter.
8. **Expansion.** `ImplementSolution()` rewrites each fixup with the chosen
   formula: `Expand()` builds the formula with SCEVExpander, placing
   invariant parts in the preheader, creating one phi per add recurrence and
   reusing instructions that already compute an expression.
   `RewriteForPHI()` handles uses in phis, where the expansion goes into the
   predecessor, splitting critical edges when necessary.
9. **Cleanup.** Dead instructions and phis are deleted,
   `replaceCongruentIVs()` merges phis that compute the same recurrence,
   `rewriteLoopExitValues()` computes values used after the loop from the
   trip count instead of carrying them through it, and debug values are
   salvaged.
10. **LoopTermFold** (split out of LSR in 2024, enabled by AVR, Mips and
    RISC-V only)
    replaces a counter that only feeds the exit test by a comparison of
    another counter against its final value.

LSR only transforms innermost loops. Outer loops keep their counters as
they come.

## What we had

Before this work, `llvm_transform/induction.py` implemented two fixed
rewrites, both target independent, which are still what runs until stage 4
replaces them:

| LLVM component | Ours |
|---|---|
| Post-increment exit test (`OptimizeLoopTermCond`) | `rotate_induction_updates()`: the loop carries the updated counter when the exit reads the old one |
| ICmpZero use `N - S` | `count_down_to_exits()`: a counter `n - X` counting to zero, when the loop also computes `n - Y` |
| Everything else | nothing |

What that leaves out, by component:

| Component | Gap |
|---|---|
| Analysis | No recurrence analysis: both rewrites match the phi and its `add` directly. Nothing sees `4 * i`, `p + 8 * i`, `sext i`, a counter updated in two steps, or an expression of two counters. |
| Uses | No notion of a use kind. An address, a compare and a plain value are not told apart, so nothing can ask what a user folds. |
| Formulas | None. The two rewrites produce one shape each. |
| Target | No cost model or legality at all: `isel_preparation()` takes no policy. |
| Solver | None; whatever matches is rewritten. |
| Exit tests | Only `icmp` feeding `br`, and for counting down only `eq`/`ne`. No `OptimizeMax`, no shadow IV. |
| Expansion | Hand-written per rewrite. No reuse of existing instructions, no generic expander. |
| Cleanup | Dead truncations only. No congruent phis, no exit values. |
| Chains, LoopTermFold | None. |

## Plan

The plan follows LLVM's structure closely enough that a loop can be compared
with LLVM's `-debug-only=loop-reduce` output step by step, but uses a much
smaller analysis than ScalarEvolution. Stages 1 to 4 exist.

### Stage 1: recurrence analysis (done)

`llvm_analysis/recurrence.py` describes the values of a loop as

    Linear = constant + sum(factor * term)
    Expression = {base + start: Linear, +, step: Linear}<loop>

at a fixed width, modulo `2^width`. Because all arithmetic is modular,
equalities it derives hold for every input without reasoning about overflow.
It mirrors the parts of SCEV that LSR relies on:

- header phis whose back-edge values add an invariant to the phi;
- `add`, `sub`, `or disjoint`, `PtrAdd`, `mul`/`shl` by a constant, `trunc`,
  `ptrtoint`, `xor` with all ones (`-1`, and `true` for `i1`, which a
  `ConstantInt` holds as 1) as a complement `-1 - x`;
- `sext`/`zext` where `nsw`/`nuw` rule out wrapping (a wrapped value is
  poison, and anything may replace poison), or where the value's range over
  the loop's constant maximum trip count fits the narrow type;
- `udiv`/`lshr` by a constant and `and` with a run of ones, of invariants,
  as SCEV builds them (`Quotient` terms);
- a pointer's `base`, kept apart as SCEV's pointer base;
- a constant byte offset from a global, which GEP lowering leaves as a
  constant expression: the global as the base plus the offset, as SCEV
  folds a constant `getelementptr`. Programs that keep their arrays in one
  global, as TSVC's `global_data`, address each array through such a
  constant. Taken as a term of its own, every array would have its own base:
  the uses of a loop could not share a formula, and the solver gave
  addresses registers or recurrences of their own, rebased its counters and
  did not count to zero where LLVM does;
- instructions outside the loop, described by their operands;
- recurrences of enclosing loops as `Rec` terms, in SCEV's canonical shape:
  a sum with such a recurrence is that recurrence with whatever does not vary
  in its loop folded into its start. `LoopRecurrences` holds the analyses of
  all loops of a function with one order of terms.

That order is the order in which terms are first described
(`LoopRecurrences.rank()`), and the expander emits a sum's terms in it, so
whatever describes values must visit them in a deterministic order: the
loop's blocks in function order, never its set of blocks
(doc/determinism.md).

A description can need itself while it is computed. A header phi does so
by its nature and stands for itself meanwhile, and so does a phi that merges
values, to tell whether they go through it. Afterwards the descriptions that
read it are dropped, and only those: each description records which phis under
analysis it read, itself or through others. Dropping all that was described
meanwhile would be simpler, but a serializer that adds up the size of one
optional field after the other is a chain of merges, each reading the sum
before it twice, and the work would double with every field.

Other values reach themselves through the proofs about extensions: the sign extension of a counter is its zero
extension where the latch's comparison bounds the counter, and describing
the comparison's operand may describe that very extension again. Mostly the
inner computation ends, as the phi it reaches stands for itself; in CPython's
`import_star` it never does. So at most `_MAX_NESTING` computations of one
description run at a time, well above what the suites need. Beyond them the
value is unknown, a term of its own, as SCEV treats a value whose
description is in progress, and what was described meanwhile is described
again when next asked. Below the limit nothing changes.

Descriptions share their subterms, as SCEV's uniqued expressions do: a
product's factors are the forms of its operands, not copies of them. The
unrolled field arithmetic of OpenSSL's curve25519 builds carries from
products of masked limbs, level upon level, and each level reads the one
below twice, so a walk along every path through such a term doubles with
each level. Whether a term is invariant in a loop and the range of a term
are therefore remembered per term object (`LoopRecurrences.invariant_in()`,
`_term_range()`), keyed by identity, since hashing a term walks it too. A
range also depends on the guards of the loop it is asked for, which are
made once per loop, so their identity is part of the key.

### Stage 2: uses (done)

`collect_uses()` is `IVUsers`: the users of the counters, found depth-first
from the header phis, newest use first as LLVM's use lists order them. The
walk keeps its own stack, so that a long chain of users does not exhaust
Python's. LoopSimplify form and LCSSA phis come first
(`llvm_transform/loop_simplify.py`), as `opt`'s pass manager provides them
to LSR. `llc` runs LSR without LCSSA: there a use after the loop is a fixup
of its own kind, such as the address of a store, where an LCSSA phi makes it
a basic use that needs the value in a register. A loop that cannot get them
is left unchanged: an edge it needs to move ends in something other than
`br` or `switch`, or a value is read behind the join of several exits. Phis
at such a join, as LLVM's LCSSA builds them with `SSAUpdater`, were tried
and reverted: the uses behind the join became basic uses, where `llc` keeps
address uses and one register fewer (benchmark log, 2026-11-26). What is
left is to take the kind of a use after the loop from the user behind its
LCSSA phi, as `llc` sees it, for the dominating exits as well.

### Stage 3: formulas, target policy, solver (done)

`llvm_transform/lsr_formula.py` holds registers, `Formula`, the legality
checks, the cost and `StrengthReductionPolicy`, the target's hooks;
`x86/strength_reduction.py` answers them as LLVM's X86 TTI does for
small-model PIC code.
Splitting nested recurrence starts is bounded to limit formula growth. At
that cutoff, the unsplit recurrence retains its integer terms and any
separately represented pointer base remains an explicit addend. A `Rec`
contains only the integer offset; retaining it alone would lose the base.
`llvm_transform/strength_reduction.py` ports `LSRInstance` up to the solver:
`OptimizeShadowIV`, `OptimizeLoopTermCond` with `OptimizeMax` (which, as in
LLVM, only knows maxima written as `select`, not the `smax` intrinsics
current clang emits, and only an equality that leaves the loop when the
counter reaches the maximum: LLVM requires the maximum to be SCEV's trip
count, which the other edge is not; test/x86/loops/lsr_maximum_edge.ll;
and the trip count is invariant, so the select must come from before the
loop; lsr_maximum_variant.ll), IV chains, fixups and uses with
offset reconciliation, invariant fixups, all reuse-formula generators, the
filtering and narrowing heuristics x86 enables, and the pruned search.

Collapsing unrolled uses indexes each zero-offset formula by its
address shape, use kind and access type. The index selects the earliest
candidate in current use order and tracks deletions and swaps.

`scripts/lsr_compare.py` checks the decisions: it runs an `opt` built with
assertions under `-debug-only=loop-reduce` and compares, loop by loop, the
cost of LLVM's solution and the uses it examines with ours. Both rewrite the
loops of a function one after the other, so a later loop sees the phis that
earlier ones added to an enclosing loop. Nearly all loops of the
benchmark programs come out alike. The analysis follows SCEV in what the
choice depends on:

- **No-wrap flags.** SCEV derives `nsw`/`nuw` of recurrences from IR flags
  where poison would be undefined behaviour, from value ranges and from trip
  counts. We have the ranges and constant maximum trip counts: an extended
  counter distributes where its values over the trip count fit its type, and
  an exit test scales by a factor where the exact products of its registers
  provably fit (`max_backedge_count()`, `value_range()`); where all their
  ranges are known, the scaled sum of the whole compare must fit as well,
  which LLVM does not check. An exit test counts towards the trip count only
  where every iteration runs it. IR flags help an
  extension through `nsw`/`nuw` arithmetic, and an exit test scales where an
  `nsw` instruction computes the scaled recurrence on every iteration and
  feeds an address, as SCEV trusts such flags (`isSCEVExprNeverPoison`).
  GEP lowering carries `inbounds`, `nusw` and `nuw` over to the index
  multiplication. Nothing reasons about poison beyond that.
  Scaling an exit test also has to divide the products back, the way
  `getExactSDiv` does: SCEV sign-extends a product `c * x` only by way of a
  zero extension, so the product must be known non-negative
  (`_divisible()`).
- **Loop guards.** SCEV narrows the range of a bound with the conditions
  that guard the loop, such as the vectorizer's minimum iteration check. We
  follow the chain of single predecessors up from the preheader and narrow
  opaque values, phis among them, by compares of `value + c` with constants
  (`LoopRecurrences.guards()`); SCEV also uses dominating conditions further
  up and more forms of compares. A guard holds for a value as it is where
  the loop is entered, so it narrows a phi but not the phi's incoming
  values, which may be those of an earlier iteration of the loop the phi
  heads.
- **Invariant arithmetic.** Products of invariants are `Product` terms, with
  common factors taken out of sums as SCEV's `getAddExpr` does; minima and
  maxima are `MinMax` terms; a recurrence of an enclosing loop takes an
  invariant factor into its start and step, so its value can be an existing
  phi there; a phi of equal incoming values and a phi that lags another
  recurrence by one iteration are recurrences. The lagging phi only where
  its start has no poison input that the other's start lacks: it reads
  that start in its second iteration, defined where its own start is
  poison, which its shifted form `{s,+,x}` would not be (SCEV shifts
  regardless; test/x86/loops/lsr_poison_lag.ll). Covering inputs leave
  out the steps of enclosing recurrences, which their first iteration
  multiplies by 0.
- **Sums with values of the loop.** SCEV describes `x + {0,+,1}` with `x`
  computed in the loop, IVUsers counts it as a use of the counter, and LSR
  takes `x` as a register evaluated at the use. Our expressions hold such
  opaque values as terms of the start that stand for their value in the
  current iteration (`describe_any()`, `varies()`). The initial formula puts
  them in a register of their own, as `DoInitialMatch` does, so that no
  recurrence ever starts from one; reassociation leaves opaque ones alone
  and combination skips them, and the expander computes them in place,
  where they dominate the use.
- **Pointer bases in reassociation.** SCEV keeps a pointer's base inside the
  sum it is part of; we keep it beside the linear form (`Expression.base`).
  `CollectSubexprs` stops splitting the start of an enclosing loop's
  recurrence three recurrences deep and returns what remains whole, base
  included; `_split_recurrence()` returns the base that stays in the start
  of what remains, so that its caller keeps the two together.
  McCat/05-eks' Jacobi addresses two rows through recurrences of three
  enclosing loops: without that, both became one address without either
  row (test/x86/loops/lsr_nested_base.ll). The depth counts SCEV's nodes:
  a sum of several operands is an add one level above them, and a start
  reached at depth three stays whole with its base and constant, while
  `{0,+,step}` remains of the recurrence. A vector epilogue inside a loop
  over columns (Linpack's daxpy) addresses `4*%s + {(4 + @a),+,804}<outer>`
  from the index `%s` its main loop stopped at: LLVM keeps `4 + @a`
  together, so the register `{(4 + @a),+,804}<outer>` that a phi of the
  outer loop already holds for the main loop is one of its candidates, and
  the epilogue counts on from `%s` with nothing to set up. Splitting the
  start into `4` and `@a` lost that candidate and rebased both pointers
  and the trip count on every entry (test/x86/loops/lsr_epilogue_resume.ll).
  A recurrence whose start is one recurrence of another enclosing loop
  keeps what remains of that one in its start, pointer base or not
  ("unless it is part of a nested recurrence that does not pertain to this
  loop"): column j of Linpack's daxpy,
  `{{(808 + @a),+,808}<k>,+,804}<j>`, splits into `808 + @a` and
  `{{0,+,808}<k>,+,804}<j>`, never `{0,+,808}<k>` alone. That part
  equals the register of column k's `{@a,+,808}<k>` once `@a` is added, and
  offering it to the y use made the search's rule that a formula use the
  registers earlier uses chose reject the x formula sharing the outer
  loop's phi: the main loop gave column k a base of its own past its
  halves' offset, one more register in all three loops
  (test/x86/loops/lsr_shared_column.ll).

What remains different:

- **Stronger ranges.** Where our guards or trip counts prove more than
  SCEV's, an extension distributes or an exit test scales where LLVM's do
  not; the choice is then ours to make, and the narrowing heuristics may end
  elsewhere than LLVM's, better or worse by its own measure.
- **Setup costs.** SCEV sees through more invariant arithmetic (`sdiv`),
  represents a mask as `zext(trunc(x /u 2^k))` and stops counting at a
  depth, and keeps a constant times a sum without a constant as a product
  where our linear forms multiply it out. These only change the last
  tie-breaker of the cost.
- **GEPs.** LSR runs on GEPs, we on their lowering, which occasionally
  splits a use differently.
- **Joined exit tests.** `OptimizeLoopTermCond` takes an exit test only
  where it is the branch condition: since LLVM 22 any instruction that
  reads the counter (#165590, for `get_active_lane_mask`), before that only
  a compare, and we follow 22. The vectorizer's early exits
  branch on `or (icmp ne mask, 0), (icmp eq i.next, n)`, and LLVM leaves
  the counter's compare a use before the increment, normalized to the old
  value; where the exit block reads the counter too, the old and the
  incremented value are then live together, which costs a copy on the
  back edge and a jump around it once branch conditions split the `or`.
  `_joined_exit_test()` looks through an `or` or `and` of the exiting block
  that only the branch reads to the one counter compare it joins, and
  makes that the post-increment use (test/x86/loops/lsr_joined_exit.ll,
  TSVC's `s332`). Only where the compare already reads the incremented
  counter: a compare of the header's phi would make the counter start a
  step early, an instruction before the loop and an increment ahead of
  the first test, more than the jump it saves in the short searches,
  `while (i < n && a[i] == x) i++`, that mostly leave on the first test
  (SPASS's `subs_PartnerTest`, cfrac's `pcmp`). llc keeps those compares
  before the increment.
- **Chains across a loop nest.** `_profitable_chain()` rates a chain by its
  own loop's cost alone (`isProfitableChain`'s register count), with no
  notion that a loop nests inside another: hoisting an address into a
  register can look free there while that register then threads as an
  extra dependency into a much hotter loop nested inside it. See
  `doc/benchmark_log.md`'s 2026-10-02 entry for a measured case.

### Stage 4: expansion and cleanup (done)

`isel_preparation()` runs `strength_reduce()` when the target passes its
policy, as x86 does; it replaces `count_down_to_exits()` and
`rotate_induction_updates()`, which stay for preparation without a policy.
Every innermost loop gets LoopSimplify form first, as `llc` gives it, so that
one analysis of the CFG (`FunctionCFG`) serves them all until a split edge
adds a block. It matters for the code too that all have the form before
the first is reduced: where two loops leave for one block, the rewrite of a
phi there splits each critical edge that passes the value, and would split
those of a loop that has no exit block of its own yet
(`test/x86/loops/lsr_shared_exit.ll`).

`llvm_transform/lsr_expand.py` is SCEVExpander in LSR mode, over a tree of
nodes built from our expressions: a recurrence reuses a header phi that computes it with
a plain increment or becomes a new `lsr.iv` phi, invariants hoist to the
outermost preheader where they are invariant, pointer sums become PtrAdds,
expansions and nearby identical instructions are reused. One deliberate
difference: LLVM hoists each fixup's expansion as far as its inputs allow and
relies on CodeGenPrepare to sink address computations back to their users;
our selector folds an address only if it is computed in its user's block, so
expansions go right before the user. A complement `-1 - x` becomes
`xor x, -1`, the program's own form, where SCEVExpander writes `sub -1, x`
and leaves the `xor` to the DAG combiner; our selection has no such fold,
and `sub i1 true, x` would select as a move, a subtraction and a mask.

A new phi is found again by the recurrence it was made for, not only by
its description. The expansion's casts are separate instructions: a start
that reads `zext(zext(trunc x))` gets a trunc and two zexts, and the
analysis describes them as one extension, which the tree does not equal.
Matching by description alone made a further phi and a further copy of the
start for each use of the same recurrence (CPython's `PyUnicode_FindChar`
kept three pointers stepping together). SCEVExpander compares SCEVs, which
fold the casts alike on both sides, so it finds its phis by the SCEV. The
congruent phi merge does not catch these copies: two copies of a start
deeper than the poison walk differ in their intermediate instructions, so
neither phi is provably poison only where the other is.

An invariant already consumed by an `icmp` and a dominating branch is
reused by its expression, including a low-bit remainder whose expanded
description uses narrower arithmetic. The consuming branch proves that
the value was non-poison on the path into the loop. A match on another
path, or before that branch, is insufficient when the original arithmetic
has poison-generating flags. Recurrences retain their explicit expansion
because the requested pre/post-increment interpretation can differ.

A compare that the rewrite turns into a test against zero reads an existing
value where one computes a register of its formula, as LLVM's expander
finds a value by its SCEV (`FindValueInExprValueMap()`) before it builds
anything: otherwise a rebuilt expression lacks the original's flags, the
six-instruction scan never finds it, and the rewrite adds instructions, a
second `sext` of a bound, or the trip count `zext (smax (%n + 1, 3))` of
an `add nuw` (heapsort's `main`), which LLVM 23 keeps as written. Our
analysis keeps no map from descriptions to values, so the search walks up
from the expression's leaves through their users (four deep, 64 values)
for instructions outside the loop that dominate the compare. The first in
program order serves, as LLVM's first value of a SCEV does, if it computes
the description without poison-generating flags; LLVM's
`canReuseInstruction()` drops such flags instead. Failing that, the compare
keeps its own operand: it read it there before, so that adds no poison.
As in LLVM's LSR mode, an expression containing a recurrence is built,
the bound of an inner loop that an outer counter computes for instance.

A header phi whose back-edge value is a phi of the loop joining plain
increments, one from each branch, is reused too, beyond LLVM's
`isExpandedAddRecExprPHI`, which follows a single chain. SCEV describes no
such phi of GEPs, so LLVM's LSR never sees the loop and leaves it alone; our
analysis describes it, and a new `lsr.iv` would then add the step once more
in the latch, next to the branches' own increments (gcc's `htab_traverse`).
Reusing the phi keeps the loop as LLVM leaves it. The rewrite expands the
branches' tests after the increment as new sums of the phi and the step;
after it, those read the branch's own increment where that dominates them.
Where the chosen formulas test before the increment instead, nothing but
the join reads the branches' increments any more, and when they all add
the same step they become one sum at the join, InstCombine's
`foldPHIArgBinOpIntoPHI`: otherwise each branch would increment and the
join copy (SIBsim4's `exon_cores`), where a new phi increments once.

Reuse of nearby identical instructions, LLVM's search of the six
instructions before the insertion point in `InsertBinop`, compares
constant operands by identity: parsing and LLVM builders use the module's
literal pool (doc/llvm_constants.md). An `add` or `mul` matches with its
operands either way round. SCEV orders a product's operands its own way
and finds the program's `mul %a, %n` as the value it already knows for
the product (`ExprValueMap`). Our order can be `%n * %a`, and without the
swap a second product and its negation went before the loop
(test/x86/loops/lsr_commuted_product.ll). The analysis recognizes a
`select` of its compared values as a minimum or maximum by the same
identity comparison, so `select (icmp sgt %x, 3), %x, 3` is
`3 smax %x` as in SCEV, not an opaque value. Casts are searched for the
same way.
LLVM's expander creates its truncations and extensions anew and leaves
them to SelectionDAG, whose nodes are unique within a block; without
that, two expansions of `zext (trunc (lshr %n, 3)) << 3` would share
only their `lshr`, and the simplifications that fold a chain of single
uses stop at a shared value: the shift, mask and shift that each alone
simplifies to `and %n, -8` would stay (CrystalMk's `Crystal_Cholesky`).
A program's instruction with flags is not reused, since a flag makes
its result poison where the expansion has a value. Sharing gives values
several uses, which the x86 selector accepts for an index scaling: it
folds a shared one into every address that reads it (doc/x86_isel.md).

A reused phi's increments lose `nsw` and `nuw`: the expressions describe
arithmetic modulo the width, and a reused counter may serve uses at
iterations where a flag made the original value poison. LLVM keeps them.
A phi whose start or step contains a recurrence of an enclosing loop is not
reused where the expansion reads that recurrence after its increment.
Equal descriptions do not mean equal poison: `(%x - %x) - 1` is described
as -1 and is poison where `%x` is. A phi is reused only where every
source of poison of its start and steps (llvm_analysis/poison.py) is one
the description reads, one that code before the loop makes undefined
behaviour where it is poison, or one that every operand whose rewrite
reads the recurrence has too: the rewrite then adds no poison to any of
them. A flag such as `nsw` or `nneg`, which the description looks through,
is a source of its own; the expander's own phis have none. Where the only
other sources are such flags on arithmetic and casts, the phi is reused
and they go, as LLVM's `canReuseInstruction()` drops the flags of the
instructions it reuses: a start `zext nneg i32 %n to i64` loses `nneg`
where declining would put a second counter beside the phi. Of two
congruent phis the one poison in fewer cases stays, or both do
(test/x86/loops/lsr_congruent_poison.ll). LLVM 23 reuses the first phi
that matches.

A counter used in a block that the entry does not reach, or by a phi on an
edge from one, has no place in the dominator tree; such operands become
poison instead of an expansion, where LLVM expands them like any other.

Only innermost loops get LoopSimplify form; an enclosing loop's
"preheader" is the single block outside it that enters its header, and may
branch past the loop too (the middle loop of test/inputs/queens.ll). LLVM
hoists only into a dedicated preheader, since llc's LoopSimplify gives every
loop one. Ours therefore speculates invariant arithmetic on the path that
skips the loop. That is safe: the expander builds `add`, `sub`, `mul`,
shifts, casts, a compare and `select`, and `udiv` only by a constant, all
without poison-generating flags, so nothing it hoists traps or adds poison.
Nor does it cost an instruction on that path in the end: only the loop
reads them, and MIR placement sinks them to the cheapest block above their
uses (doc/placement.md), in queens the split edge that enters the middle
loop. An enclosing loop that several edges enter, or an `invoke` whose result
the hoisted code may read, has no such block and gets a preheader
(`enter_loop()`, test/x86/loops/lsr_outer_entry.ll); where its edges cannot be
moved, as those of a `callbr`, the loops in it are not reduced. Giving every enclosing
loop a dedicated preheader waits for broader reuse. A new block has
no nearby expressions to reuse, so even an available extension can be
rebuilt there.

Only natural loops count, those whose header dominates all their blocks,
which are the only loops LLVM's LoopInfo knows: `function_loops()` of
`llvm_analysis/loops.py` finds loops from their back edges, as LoopInfo does,
so LoopSimplify, LCSSA, the reduction and the expander's hoisting never see
a cycle entered elsewhere (bzip2's `BZ2_bzDecompress`, SPASS's main). Its
blocks belong to the natural loops around it, and the natural loops inside
it are loops of their own, as in LoopInfo, including one whose header is
where a depth-first walk enters the cycle (test/x86/loops/lsr_irreducible.ll).
The machine passes' loop analysis, `graph.loops.compute_loopinfo()`, calls
such a cycle a loop, which suits their frequencies and costs; taken for
LLVM's loops, it once gave an irreducible cycle a preheader, a merged latch
and dedicated exits, and its recurrence analysis assumed a header that
dominates the loop.

`_Instance.implement()` follows `ImplementSolution()` and the cleanup of
`ReduceLoopStrength()`: `Expand`/`Rewrite`/`RewriteForPHI` (which splits a
critical edge where needed; an unwind edge, which LLVM splits with
`SplitLandingPadPredecessors()`, stays, and the expansion goes in front of
the invoke, unless it reads the invoke's result: then the normal edge is
split for it, test/x86/loops/lsr_invoke_phi.ll), `GenerateIVChain`, deletion of dead
instructions and dead phi cycles, together with what only fed them (an inner
counter's start computed in the outer loop, test/x86/loops/lsr_dead_start.ll),
moving reused counters' increments to the increment position, and merging
congruent phis. The LCSSA phis added for the analysis are folded back.
Congruent phis are merged in the loops around the innermost ones too, once
those are done and inner loops before outer ones, as `ReduceLoopStrength()`
runs `replaceCongruentIVs()` for every loop it visits; only where such a
loop is in LoopSimplify form already, since it gets no preheader or latch
made for it. Of two such phis the one poison in fewer cases stays there
too, with what the code before the loop's preheader rules out
(test/x86/loops/lsr_congruent_poison.ll, `@outer_poison_start`). An
increment replaced goes with the dead instructions, as in LLVM's
`DeadInsts`.

The dead instructions are those of LLVM's `DeadInsts`, the values the
rewrite replaced, among them the old operand of an exit test that now
compares with a counter's start folded in
(test/x86/loops/lsr_dead_operands.ll), and then whatever only they read.
The arms and compare of a maximum that `OptimizeMax` dropped join them;
LLVM leaves those to later passes. Nothing else is visited: a sweep of
the whole function would cost time quadratic in its loops and delete
dead code of the input that strength reduction has no part in.

A split edge's phi entry keeps its place, as in `SplitCriticalEdge()`, so
that `RewriteForPHI`'s walk over the entries goes on with the next one: a
phi reading the counter on two critical edges gets both rewritten
(test/x86/loops/lsr_critical_phi.ll). Since LLVM 23 that split preserves
LCSSA: an exit block reached from two blocks of the loop becomes two, and
the second edge's entry is then a new LCSSA phi rather than the counter, so
LLVM rewrites only the first edge there and keeps the old counter live for
the other. We split the edges without the extra block and rewrite both.

A use that reads the counter after the increment reads a register one
step lower: `{0,+,%step}` becomes `{0 - %step,+,%step}`, whose first value
is poison where `%step` is, where the program read 0, even into a
`noundef` argument. LLVM 23's `opt -passes=loop-reduce` rebases such a
use regardless. Ours moves a use after the increment, for an exit test or
a use behind the loop, only where every input of the step that may be
poison (llvm_analysis/poison.py) is one the start reads already, one the
user is poison with anyway, or one that code dominating the user makes
undefined behaviour where it is poison: a branch on it, a `noundef`
argument, an address, a divisor (`programUndefinedIfPoison()`;
test/x86/loops/lsr_poison_stride.ll).

`rewriteLoopExitValues()` in LSR's mode follows: an exit phi reading a
counter that the loop uses for nothing but its own update gets the value
computed from the exit count instead, where that is cheap, and the counter
dies. Exact exit counts are those of `eq`/`ne` exits with a step of 1 or -1.
Both the header phi and its update must have no other uses: an address or
stored value that keeps either live makes recomputing its exit value extra
work, even when the exit reads the other half of the recurrence.

Checks: `test/unit/test_strength_reduction.py` compares decisions and
rewritten loops with LLVM's; every program of the benchmark corpus is run
under `lli` before and after the rewrite, and the benchmark programs that
our backend compiles are checked against their reference outputs.

### Stage 5: the rest

In order of expected use:

- Exact exit counts of relational exits and of steps other than 1 and -1,
  for `rewriteLoopExitValues()`.
- The SCEV features listed under stage 3.
- Other exit tests: `select`, `switch`, compares combined with `and`/`or`.
- LoopTermFold, off on x86; worth having only for another target.

### Left out

- Salvaging debug values through LSR rewrites (doc/debug_info.md).
- The SCEV features LSR only consults indirectly: trip counts of loops with
  several exits, `smax`/`umin` expressions beyond the trip-count pattern of
  `OptimizeMax`, and the cache that lets `opt` share SCEV between passes.

## Relation to the rest of the backend

- **Selection** matches addresses with `match_address()`, which opens an
  expression only if the address is its single use in the same block. LLVM
  relies on CodeGenPrepare to sink address computations into the user's block
  for the same reason. An Address formula therefore has to be expanded next
  to its load or store, or selection will not fold it.
- **Placement** hoists invariant parts out of the loop anyway, so the
  expander need not be careful about where it puts them; it does need to put
  recurrence updates where the loop carries them.
- **Repeated steps.** An unrolled body steps its position once per copy,
  `x1 = x + s`, `x2 = x1 + s`, and so on to the value the loop carries on.
  Where the solver gives every other reader of `xk` a formula of its own,
  `x + k*s` with the multiple outside the loop, the steps stay as a chain
  that only the next round reads: as many additions in a row as the body
  has copies. `R_COMBINE_REPEATED_ADDS` (`isel/generic_rewrite.py`) makes
  such a chain one addition of a multiple, wherever nothing else reads
  the sums between; LLVM's expander leaves the chain to its IV chains and
  llc emits it.
- **Scheduling** reads a loop-carried value before computing the next one
  (`doc/scheduling.md`), which is what makes a post-increment use pay off
  after allocation.
- **Macro fusion**: LLVM keeps a compare next to its branch so the two fuse.
  Our scheduler already places a flag definition next to its consumer.

## Expansion choices kept for parity

In invariant_phis_check.ll, starting at `a - s` lets the increment
supply the first use. Starting at `a` would remove a setup subtraction
but overlap the old and new counter, requiring a copy for a two-address
add in the loop. In short_rows.ll a pointer counter with a null start
and a ptrtoint needs the same indexed address as an integer counter.
The cast costs no instruction.

Keep register choices in insertion order in
`_narrow_by_picking_winner_regs` and swap the final formula into a
deleted formula's position. These deterministic tie breaks match the
decisions compared by scripts/lsr_compare.py.
