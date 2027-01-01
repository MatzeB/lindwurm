# Branch probabilities

Every frequency-driven decision of the backend — register allocation's
spill and split costs, block layout's chains and loop rotation, edge-move
hoisting, tail duplication, frame layout's shrink wrapping, `vzeroupper`
placement, code placement — reads expected block visits from
`analysis/block_frequency.py`, and those come from branch probabilities.
This document describes where the probabilities come from, what LLVM does,
and what we take over.

## What the backend did before (until dd8f7c2)

There was a single source, `compute_branch_probabilities()` in
`analysis/block_frequency.py`, called afresh on the current MIR CFG by every
consumer (`ir_transform/placement.py`, `regalloc/regalloc.py`,
`scheduler/block_layout.py`,
`scheduler/edge_moves.py`, `scheduler/tail_duplication.py`, `x86/frame.py`
`_block_frequencies()`, `x86/vzeroupper.py`, `x86/cost.py`, `cg_test.py`,
`asm2mir/cost.py`). It gives every edge weight 1, an edge leaving the
source's innermost loop weight 0.1, and with `target_weight=edge_target_weight`
(`mir/mifunction.py`) an edge into a landing pad `LANDING_PAD_WEIGHT`
(2^-20). The weights are normalized per block. `x86/cost.py`,
`cg_test.py` and `asm2mir/cost.py` leave out the landing pad weight.

So a two-way branch was 50/50 unless one side leaves a loop, and a loop
whose latch is its only exit ran 11 times per entry. A loop with an early
exit has two exiting branches of 1/11 each and runs about 6 times; one with
twelve exits fewer than 1.5 times (`doc/block_layout.md`, "Rotation").
Nothing knew about `unreachable`, `noreturn` or `cold` calls, null tests or
`!prof` metadata. Two places made their own local guess instead:

- `isel/branch_conditions.py` `_Edges.hot()` — staying in a loop and not
  going where only `unreachable` follows — to decide whether to split
  `and`/`or` conditions into two branches;
- `isel/switch.py` takes `SwitchFacts.case_weights`, but nothing supplies
  them, so every case is equally likely.

`!prof` attachments are parsed and kept as metadata nodes on the LLVM
instructions (`llvm_ir/metadata.py`); generic MIR operations pointed at
their LLVM instruction then, but nothing read the weights, and x86
instruction selection dropped them with the operation.

## What the input carries

Statistics over the backend's inputs (`grep` over the IR text, then the
classification of the probabilities `opt -passes='print<branch-prob>'`
(LLVM 23.1) computes for the same files):

| | ks_KS-2.ll | test/**/*.ll (171 files) |
|---|---|---|
| conditional `br` | 101 | 301 |
| `br` with `!prof` | 0 | 1 |
| `switch` (with `!prof`) | 0 (0) | 10 (0) |
| `llvm.expect` calls left | 0 | 0 |
| `!llvm.loop` attachments | 41 | 0 |
| `unreachable` | 2 | 5 |
| `invoke` | 0 | 7 |
| calls to `cold` functions | 2 | 0 |
| calls to `noreturn` functions | 2 | 0 |
| LLVM: loop exit 1/32 | 39 | 143 |
| LLVM: pointer/zero/float 20:12 | 41 | 46 |
| LLVM: unreachable/cold, > 99.9% | 3 | 6 |
| LLVM: 50/50 | 18 | 104 |
| LLVM: switches (multiway) | 0 | 10 |

clang `-O3` IR without profile data has no `!prof` at all except where the
source used `__builtin_expect`, `[[likely]]` or the like (lowered to
`!prof !{!"branch_weights", i32 2000, i32 1}`); `!llvm.loop` holds only
`mustprogress` and unroll hints, which LLVM's branch probabilities ignore.
What matters is therefore the static heuristics: LLVM predicts 80 of ks'
101 conditional branches as other than 50/50, we predicted 39, all with a
different loop exit probability (1/11 against 1/32).

## LLVM

### BranchProbabilityInfo

`llvm/lib/Analysis/BranchProbabilityInfo.cpp` computes, for every block
with two or more successors, the probability of each successor slot as a
31-bit fixed point fraction (`BranchProbability`, denominator 2^31). The
heuristics are tried in order and **the first that applies wins**:

1. **Metadata** (`calcMetadataWeights`): `!prof branch_weights` of a
   `br`, `switch`, `indirectbr`, `invoke` or `callbr`, normalized; an edge
   into a block estimated unreachable (below) is capped at the raw
   probability 1/2^31, and the rest distributed proportionally over the
   other edges. Weights that give a loop's back edge zero while another
   edge has some stay, as in LLVM; only block layout passes them over for
   the estimate (doc/block_layout.md, "Joins and profile data").
2. **Estimated block weights** (`calcEstimatedHeuristics`), the newer
   replacement of the separate loop, unreachable, cold and invoke
   heuristics. `estimateBlockWeights()` first assigns weights to blocks:
   `unreachable`-terminated 0 (or 1 when it holds a `noreturn` call),
   exception pads 1, blocks with a call to a `cold` function 0xffff;
   unknown blocks count as DEFAULT 0xfffff. A weight is propagated up the
   dominator tree to every block the weighted one post-dominates, but not
   across loop boundaries; a block whose successors all have weights takes
   their maximum, and a loop whose exits all have weights takes the maximum
   of those as its weight for edges entering it.
   Loop membership uses block intervals. Entry and exit queries share
   adjacency bounds across the entire loop tree and skip ranges whose edges
   stay inside the loop. Entries retain the worklist's original scope and
   predecessor order because either of two predecessors can set a common
   dominator's weight first. Then each successor's
   weight is that of its block (of its loop for an edge entering one); an
   edge leaving the loop has it divided by the trip count
   `LBH_TAKEN_WEIGHT / LBH_NONTAKEN_WEIGHT` = 124/4 = 31, at least 1; an
   edge to a block that `computeUnlikelySuccessors()` shows sets the
   condition the other way next time (a counter reset in a loop) has it
   halved. If no successor has an estimated weight and none leaves a loop,
   this heuristic does not apply. A plain loop latch thus gets 31:1 =
   96.875% : 3.125%, an exit into `unreachable` 0, into a `noreturn`
   call 1 : 0xfffff.
3. **Pointers** (`calcPointerHeuristics`): `icmp eq` of pointers is false,
   `ne` true, with 20:12 (62.5%).
4. **Zero** (`calcZeroHeuristics`): `icmp` against 0 (`eq` unlikely, `ne`,
   `sgt` likely, `slt` unlikely), against 1 (`slt` unlikely), against -1
   (`eq` unlikely, `ne`, `sgt` likely), and `eq`/`ne` of the result of
   `strcmp`-like library calls with any constant, 20:12 — except when the
   compared value is an `and` with a power of two, a single bit test.
5. **Floating point** (`calcFloatingPointHeuristics`): `fcmp` equality
   unlikely 20:12, `ord` likely and `uno` unlikely 2^20-1 : 1.

Without any of these, `getEdgeProbability()` returns 1/n per successor.

LLVM does not combine heuristics. The Dempster–Shafer combination of Ball
and Larus' heuristics (Wu and Larus, "Static branch frequency and program
profile analysis", 1994) is what GCC's `predict.cc` does; LLVM always used
the first-match chain above, from the first version of the file onwards.
We follow LLVM, so that our results can be checked against `opt`.

### Machine code

`MachineBranchProbabilityInfo` computes nothing. SelectionDAG isel copies
the IR probabilities onto the successor lists of the machine blocks
(`MachineBasicBlock::addSuccessor(Succ, Prob)`), splitting them where
lowering creates new branches: a `switch` tree gets for each comparison the
sum of the probabilities of the cases on each side, and an `and`/`or` split
into two branches (`FindMergedConditions`) gives the first branch
`(pT + pF/2, pF/2)` for `and`, `(pT/2, pT/2 + pF)` for `or`, normalized, and
the second `(pT, pF/2)` resp. `(pT/2, pF)`. Machine passes then maintain the
successor probabilities as they edit the CFG; a block whose successors were
added without one is treated as uniform. Machine block frequency is the
same `BlockFrequencyInfoImpl` as on IR: loops are summarized inside out,
their scale is 1/exit mass (4096 for one without exits).

`MachineBlockPlacement` consumes them as edge frequencies and as
probabilities against thresholds: an edge is hot above 80% without profile
(`-static-likely-prob`, `isEdgeHot()`), a triangle may break topological
order only above that bias, a successor is chosen for the layout chain
when its probability beats `getLayoutSuccessorProbThreshold()`. Loop
rotation uses `findBestLoopTop()`/`findBestLoopExit()` from edge
frequencies, and only with profile data `rotateLoopWithProfile()`, which
prices every rotation. (There is no `CompleteLoopWeight` in LLVM.)

## Design

- **Where the probabilities are computed.** LLVM's heuristics need what
  only the LLVM IR still has: pointer types, `fcmp` predicates, the callee
  attributes of a call, the library function behind a call, `!prof`. x86
  MIR has none of it. So, as in LLVM, the analysis runs on the LLVM
  function, at the transfer to MIR (`llvm2mir`), and the result goes with
  the branches. The algorithm is target independent and generic over the
  graph (`analysis/branch_probability.py`, like `block_frequency.py`); the
  facts about blocks and conditions come from an adapter for LLVM IR
  (`llvm_analysis/branch_probability.py`). No x86 policy is involved.
- **Where they live.** On the block, in
  `MIBlockProperties.successor_probabilities`, one numerator out of 2^31 per
  outgoing edge slot. Replacing a terminator or its operation properties leaves
  them intact. `llvm2mir` also gives a `g.select` a `probabilities` attribute for
  a future branch on its condition, from its `!prof` or the heuristics. That
  stays select metadata until lowering creates edges and assigns their block
  probabilities. MIR text retains the existing spelling last in the
  terminator's brackets,
  `x.JCC_1 [$x.equal, probabilities=(0x30000000, 0x50000000)]`
  (doc/mir_syntax.md). Probabilities that are the branch's own `!prof`
  weights, measured or `__builtin_expect`'s, are marked as such
  (`profiled_probabilities`, `profiled=true` after them in MIR text); a
  branch PGO left without weights or one marked `!"unknown"` has the
  estimate and no mark. Block layout takes profile odds only at marked
  branches (doc/block_layout.md, "Joins and profile data").
  `successor_probabilities(block)` in
  `mir/mifunction.py` reads them directly; the verifier diagnoses a tuple
  that does not match its outgoing edges. Edge slots are what CFG edits
  preserve: critical edge splitting keeps the slot
  of the split edge, block layout retargets edges in place, and a pass that
  splits a block (select lowering, masked memory, cmov conversion, branch
  condition splitting) moves the probabilities explicitly with the outgoing
  edges. Shared suffix splits use `move_successor_probabilities()`, and
  copies `copy_successor_probabilities()`; both carry the mark along. A
  branch derived from a marked one (the parts of a split condition, the
  tree of a lowered switch, a lowered select with its own weights) keeps
  the mark; one a pass makes with weights of its own does not. Late
  combining rewrites arithmetic without replacing branch terminators. Return duplication replaces unconditional jumps with copies
  of single-successor returns or tail calls; conditional predecessor
  branches retain their terminators and ordered probability slots. Such
  single-successor terminators need no explicit tuple: their probability
  is implicit. The MIR verifier accepts explicit probabilities only for
  multiple successors and checks the edge count and sum within rounding.
- **New branches** get probabilities as LLVM's isel gives them:
  - x86 selection copies them onto `JCC_1`, the jump table's `JMP64r` and
    the invoking call, whose edges keep the generic order;
  - switch lowering (`isel/lower_switch.py`) passes the case probabilities
    to the planner as case weights, and gives every comparison, range check
    and bit test of the tree the probability mass of the selector values on
    each side, the default's spread evenly over the values that are no
    case, and a jump table the mass of each destination;
  - splitting `and`/`or` conditions (`isel/branch_conditions.py`) uses
    `FindMergedConditions()`' formulas, generalized to n parts by sharing
    the early edge evenly: for `and` the branch on part k of n goes on with
    pT + pF (n - k - 1) / n and leaves with pF / n, normalized; `or`
    swaps the roles;
  - a lowered select gets its `!prof` weights or, as CodeGenPrepare's
    branch is then seen by BranchProbabilityInfo, the comparison
    heuristics of its condition.
  - the branch around a `sqrt` library call that may set `errno`
    (`isel/partial_libcalls.py`) gets the weights of an unordered
    comparison, 2^20-1 : 1 against the call, where LLVM's
    PartiallyInlineLibCalls sets none (doc/isel.md, "Square roots that set
    errno").
  Cmov conversion and the masked-memory expansion add branches without
  probabilities, as LLVM's do.
- **Blocks without probabilities** — branches made after the transfer that
  do not set any, imported assembly, hand-written MIR — get the local part
  of LLVM's estimate (`mir/branch_probability.py`): every successor the
  default weight 0xfffff, a dead end (a block without successors other than
  the exit) the `noreturn` weight 1, a landing pad the unwind weight 1, and
  an edge leaving the loop its weight divided by 31. That replaces the old
  0.1 exit weight and the separate landing pad weight.
- **Consumers** call `mir_branch_probabilities(loops)` instead of
  `compute_branch_probabilities()`. Probabilities are floored at 2^-31
  there: an exact zero (an edge into `unreachable`) would make a loop
  whose other exits it is look infinite. `isel/branch_conditions.py` asks
  whether an edge is hot, above 80%, as LLVM's
  `shouldKeepJumpConditionsTogether()` does, and keeps its old structural
  test only for blocks without probabilities.

## What changed for the consumers

Frequencies, and with them every decision weighed by them, now follow
LLVM's static model. The direct effects, from the test expectations that
moved (each reviewed):

- loops: a single-exit loop is estimated at 32 iterations instead of 11,
  one with two exiting branches at 16 instead of 6;
- `x == 0`, `p == null`, `x < 0` are predicted false and `x > 0`,
  `x >= 0` true at 62.5%, so layout lets the likely side fall through and
  the allocator puts its spill code on the other (shrink_wrap_cursor,
  regalloc_loop_constants, binarytrees);
- blocks that end in `unreachable` or call `cold` or `noreturn`
  functions, and their dominators that they post-dominate, are cold;
- `!prof` and `__builtin_expect` count (regalloc_loop_cold_pressure now
  states its rare path that way).

Loop rotation (`doc/block_layout.md`, "Rotation") still lets a loop's
iterations decide and uses entries and exits only to break ties. With exits
at 1/32 per exiting branch a loop with twelve exits is still estimated at
under three iterations, so weighing entries against iterations would still
mislead on such loops; that needs measuring first.

## Printing them

`cg_test.py --print-analysis=cfg.frequency` prints each block's frequency,
its in-edge frequencies and its out-edge probabilities as fractions, marked
`recorded` or `estimated` (doc/regalloc_flow.md, "Printing the CFG analyses");
`test/mir/analysis_frequency.mi` shows the estimate on loops, dead ends,
irreducible and closed cycles.

## Not implemented

- LLVM's machine passes update probabilities for general tail duplication
  and branch rewrites. Our return duplication copies only single-successor
  exits; it does not duplicate a conditional terminator. Any future pass
  replacing a multi-successor terminator must transfer its ordered
  probabilities when the edges stay the same, or recompute them for the
  new edges.
- `BlockFrequencyInfoImpl`'s infinite-loop scale of 4096: our frequencies
  solve the system exactly up to `EXACT_IRREDUCIBLE_LIMIT` blocks,
  approximate larger irreducible regions by LLVM's power iteration, with
  the `!irr_loop` header weights held fixed as LLVM holds them
  (analysis/README.md), and cap at 10^6.
- Profile data beyond `!prof` branch weights: `function_entry_count` only
  as whether it is above 0 (`PROFILED`), no value profiles.
- `MachineBlockPlacement`'s probability thresholds other than the hot edge:
  our layout has its own rules (doc/block_layout.md).

## Risks for a timing run

Static model only; nothing here was timed. What to watch:

- **nsieve (sieve loops).** `flags[i] == 0` is predicted false, so the
  prime path counts as likely, although composites are common in a real
  sieve. Join arguments now weigh the known loop-header destination as
  well as their incoming locations (doc/regalloc.md), preventing the count
  from changing register between the join and header. The probability
  heuristic itself is unchanged; its other placement decisions still need
  measurement.
- **binarytrees.** `depth > 0` and `left != null` are predicted likely, but
  half the calls are leaves: `bottom_up_tree` pushes rbx on every call,
  `delete_tree` takes a branch on its recursive path.
- **Loop alignment.** Innermost loops entered by fall-through are aligned
  when they run eight times per entry; with 1/32 exits more of them pass,
  among them multi-exit loops such as q2's column check, which pay their
  padding on every entry.
- **Joins of live-through values** now sum the weights of matching complete
  incoming location bundles. This lets matching early exits keep their
  registers at a shared return (the best_pair test), without per-value
  choices introducing register permutations. Static edge weights can still
  favor the wrong bundle for a workload; measure paths through the loop as
  well as early returns.
- **ks FindMaxGpAndSwap** should gain: fewer copies in its middle loop
  (doc/benchmark_log.md, 2026-10-14).

## The port

`analysis/branch_probability.py` is LLVM's `BPIConstruction` over a generic
graph: `estimateBlockWeights()` with the same work lists, propagation to
the dominators a block post-dominates (a post-dominator tree below a
virtual exit; nodes that reach no exit are not in it), loop weights from
their exits, and the first-match chain with LLVM's integer arithmetic,
rounding and scaling, so that the numerators are bit-identical. The
adapter `llvm_analysis/branch_probability.py` reads the IR: `unreachable`
and `noreturn` calls, exception pads, `cold` calls (on the call or its
callee), `!prof branch_weights` with or without the `!"expected"` origin,
the pointer, zero (including `strcmp`, `strncmp`, `strcasecmp`,
`strncasecmp`, `memcmp`, `bcmp` by the callee's name, where the call's
type is the callee's) and floating point comparisons, and the
counter-reset pattern of `computeUnlikelySuccessors()`, folding integer
operations.

One LLVM quirk is kept on purpose: `calcFloatingPointHeuristics()` asks
`isTrueWhenEqual()`, which holds only for the unordered predicates, so of
the equalities only `fcmp ueq` is predicted false; `oeq`, as clang emits
it for `==`, is predicted true at 62.5%.

Two more are kept because the numbers must be LLVM's. `calcZeroHeuristics()`
takes the library function `getLibFunc()` sets and ignores its answer, and
the function is set before the prototype is checked: a callee with one of
the names counts whatever its arguments, result and linkage, as long as
`getCalledFunction()` gives it, which needs the call's type to be the
callee's. `hasFnAttr()`, which finds `noreturn` and `cold` callees, has no
such condition: it reads the attributes of any function the call names
(`dyn_cast<Function>(getCalledOperand())`), whatever the call's type.

Left out: `@llvm.experimental.deoptimize`, which nothing we compile calls;
the library function check is by name, not by TargetLibraryInfo's
prototype tables.

### Checking against LLVM

`scripts/branch_probability_compare.py FILE.ll...` runs
`opt -passes='print<branch-prob>'` and compares every edge. On ks_KS-2.ll
all 101 branching blocks agree, on the test inputs that opt accepts all
309, and on `test/inputs/branch_probability.ll`, which has one branch per
heuristic, all 34; `test/unit/test_branch_probability.py` holds opt's
numbers for the latter.
