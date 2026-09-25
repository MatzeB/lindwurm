# Loop strength reduction

What LLVM's loop strength reduction (LSR) does, how far `isel/induction.py`
covers it, and the plan to reach the same capability. The document is the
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

Our place for it is the preparation before selection (`isel_preparation()`),
after GEP lowering: addresses are then plain `PtrAdd` chains, which is what
LSR sees too after SCEV has looked through GEPs.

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
   keeps.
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

## What we have

`isel/induction.py` implements two fixed rewrites, both target independent:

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
with `llc -debug-only=loop-reduce` step by step, but uses a much smaller
analysis. SCEV's generality (nested recurrences, `smax`/`umin`, trip counts
of arbitrary loops, caching across passes) exists for all of `opt`; LSR needs
little of it.

### Stage 1: recurrence analysis

`llvm_analysis/recurrence.py` describes the values of one loop as

    Linear = constant + sum(factor * atom)           (atoms: invariant values)
    Recurrence = {start: Linear, +, step: Linear}<loop>

at a fixed width, modulo `2^width`. An *atom* is a value defined outside the
loop, or an argument or constant; a value of an outer loop is an atom of the
inner one, since LSR works on innermost loops only. The analysis opens

- header phis whose back-edge values are the phi plus an invariant;
- `add`, `sub`, `mul` and `shl` by a constant, `PtrAdd`;
- `trunc` (exact modulo the narrower width);
- `sext`/`zext` of a recurrence only where the flags prove the value does not
  wrap (`nsw`/`nuw` on the update, as SCEV's no-wrap flags) or of an
  invariant, which stays an atom;
- `ptrtoint`/`inttoptr` of equal width.

Anything else is an opaque value: invariant if defined outside the loop,
otherwise not analysable, which makes a use of it uninteresting. Because all
arithmetic is modular, equalities it derives hold for every input without
reasoning about overflow, the same argument that makes the current rewrites
exact.

Tests: unit tests that parse a loop and print the description of each value,
as `test/unit/test_induction.py` does for the rewrites.

### Stage 2: uses

Collect, per innermost loop, the interesting uses (a value described by a
recurrence of the loop, used by an instruction that is not) and classify
them:

- **Address**: the pointer of a load or store, including through the
  `PtrAdd` chain that the selector's `match_address()` would fold.
- **ICmpZero**: an `eq`/`ne` compare feeding the exit branch, against an
  invariant.
- **Basic**: any other use in the loop.
- **Exit**: a use after the loop (LLVM's `Special` together with the exit
  values of `rewriteLoopExitValues`).

Each use records whether it reads the value before or after the update,
which is what the rotation decides today.

### Stage 3: formulas, target policy, solver

A `Formula` with LLVM's fields, canonicalised the same way, and the
generators of LLVM's list, in the same order. Each is a few dozen lines once
the analysis is there. The target is asked through a policy object passed to
`isel_preparation()`, as `CSEPolicy` is passed to placement:

    class StrengthReductionPolicy(Protocol):
        def legal_address(self, formula: Formula) -> bool
        def scale_cost(self, formula: Formula) -> int
        def legal_add_immediate(self, value: int) -> bool
        def legal_compare_immediate(self, value: int) -> bool
        def registers(self) -> int
        def cost_less(self, a: Cost, b: Cost) -> bool

The x86 implementation mirrors `X86TargetLowering::isLegalAddressingMode`
(one base, one index scaled by 1, 2, 4 or 8, or by 3, 5 or 9 without a base,
a signed 32-bit displacement, and in PIC code a global only without offset or
scale),
`X86TTIImpl::getScalingFactorCost` (1 when the scaled register comes with a
base register), 32-bit signed immediates, and `isLSRCostLess` (instructions,
then registers, then the rest). A target-neutral default keeps the
preparation usable without one.

The solver is LLVM's: the baseline cost of the loop as it is, narrowing
heuristics above the complexity limit, depth-first search with pruning. The
narrowing heuristics come in the order LLVM applies them, so that the same
loop yields the same choice.

Tests: unit tests on formula generation for a use and on the solution for
small loops, with the expected formulas taken from `-debug-only=loop-reduce`
output of `llc`.

### Stage 4: expansion and cleanup

A small expander for `Linear` and `Recurrence`: invariant parts in the
preheader (the block entering the header, which `split_critical_edges` is too
late to create, so the preparation adds one where needed), one new phi per
chosen recurrence register, reuse of an existing instruction that computes
the same expression. Then dead-code deletion, removal of dead phis, merging
of congruent phis, and exit values computed from the final counter.

At this point `count_down_to_exits()` and `rotate_induction_updates()` become
two consequences of the general pass (an ICmpZero use and a post-increment
use) and are removed, their tests kept as tests of the pass.

Tests: execution tests in `test/` that run loops through our backend and
compare their output with the values the program must print, including the
wrap-around cases of `test/induction.ll` and `test/narrow_arith.ll`: narrow
counters, counters crossing zero, steps other than one, negative steps,
pointer counters, loops that run zero times and loops whose exit value is
used.

### Stage 5: the rest

In order of expected use:

- `OptimizeMax`, for the trip counts rotated loops compute with `smax`/`umax`.
- Other exit tests: `select`, `switch`, compares combined with `and`/`or`,
  and relational compares (`ult`/`slt`) that can count down where the
  counter provably does not wrap.
- `OptimizeShadowIV`.
- IV chains, which x86 enables: they apply to unrolled loops that access
  `p[i]`, `p[i+1]`, ... through separate counters.
- LoopTermFold, off on x86; worth having only for another target.

### Left out

- Debug info salvaging: we carry metadata but do not interpret it, and
  nothing in the backend emits debug locations yet.
- Nested recurrences (`{{a,+,b}<outer>,+,c}<inner>`) as registers: outer
  loops are not transformed, so an outer recurrence is only ever an atom.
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
- **Scheduling** reads a loop-carried value before computing the next one
  (`doc/scheduling.md`), which is what makes a post-increment use pay off
  after allocation.
- **Macro fusion**: LLVM keeps a compare next to its branch so the two fuse.
  Our scheduler already places a flag definition next to its consumer.
