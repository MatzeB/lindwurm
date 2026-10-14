# Branch probabilities

Every frequency-driven decision of the backend — register allocation's
spill and split costs, block layout's chains and loop rotation, edge-move
hoisting, tail duplication, frame layout's shrink wrapping, `vzeroupper`
placement, code placement — reads expected block visits from
`analysis/block_frequency.py`, and those come from branch probabilities.
This document describes where the probabilities come from, what LLVM does,
and what we take over.

## What the backend did before

There was a single source, `compute_branch_probabilities()` in
`analysis/block_frequency.py`, called afresh on the current MIR CFG by every
consumer (`ir_opt/placement.py`, `regalloc/regalloc.py`,
`regalloc/order.py` `allocation_frequencies()`, `scheduler/block_layout.py`,
`scheduler/edge_moves.py`, `scheduler/tail_duplication.py`, `x86/frame.py`
`_block_frequencies()`, `x86/vzeroupper.py`, `x86/cost.py`, `cg_test.py`,
`asm2mir/cost.py`). It gives every edge weight 1, an edge leaving the
source's innermost loop weight 0.1, and with `target_weight=edge_target_weight`
(`mir/mifunction.py`) an edge into a landing pad `LANDING_PAD_WEIGHT`
(2^-20). The weights are normalized per block. `regalloc/order.py`,
`x86/cost.py`, `cg_test.py` and `asm2mir/cost.py` leave out the landing
pad weight.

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
instructions (`llvm_ir/metadata.py`); generic MIR operations still point at
their LLVM instruction (`LLVMSource`), but nothing read the weights, and
x86 instruction selection drops them with the operation.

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
   other edges.
2. **Estimated block weights** (`calcEstimatedHeuristics`), the newer
   replacement of the separate loop, unreachable, cold and invoke
   heuristics. `estimateBlockWeights()` first assigns weights to blocks:
   `unreachable`-terminated 0 (or 1 when it holds a `noreturn` call),
   exception pads 1, blocks with a call to a `cold` function 0xffff;
   unknown blocks count as DEFAULT 0xfffff. A weight is propagated up the
   dominator tree to every block the weighted one post-dominates, but not
   across loop boundaries; a block whose successors all have weights takes
   their maximum, and a loop whose exits all have weights takes the maximum
   of those as its weight for edges entering it. Then each successor's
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

## Design (plan)

- **Where the probabilities are computed.** LLVM's heuristics need what
  only the LLVM IR still has: pointer types, `fcmp` predicates, the callee
  attributes of a call, the library function behind a call, `!prof`. x86
  MIR has none of it. So, as in LLVM, the analysis runs on the LLVM
  function, at the transfer to MIR (`llvm2mir`), and the result goes with
  the blocks. The algorithm is target independent and generic over the
  graph (`analysis/branch_probability.py`, like `block_frequency.py`); the
  facts about blocks and conditions come from an adapter for LLVM IR.
- **Where they live.** On the MIR block, as
  `MIBlockProperties.successor_probabilities`: one numerator out of 2^31
  per outgoing edge slot, as LLVM's MIR prints them. Slots are what every
  CFG edit preserves: critical edge splitting keeps the slot of the split
  edge, block layout retargets edges in place. Passes that split a block
  and move its outgoing edges to the tail (select lowering, masked memory,
  cmov conversion, branch condition splitting) move the probabilities with
  them; passes that make new branches assign them as LLVM's isel does
  (switch trees from case probabilities, condition splitting with the
  formulas above). x86 instruction selection copies them with the block.
  The MIR verifier checks that a block's probabilities match its successor
  count, and MIR text carries them, so captures and single-pass tests keep
  them.
- **Blocks without probabilities** — branches made after the transfer that
  do not set any, hand-written MIR — get the structural part of LLVM's
  estimate locally: an edge into a block ending in `unreachable`/trap or
  into a landing pad is weighted as LLVM weighs those, an edge leaving the
  loop has its weight divided by 31. That replaces the 0.1 exit weight.
- **Consumers** call one function, `mir_branch_probabilities()`, instead of
  `compute_branch_probabilities()` with or without the landing pad weight.
  `isel/branch_conditions.py` asks whether an edge is hot (above 80%) as
  LLVM's `shouldKeepJumpConditionsTogether()` does, and switch lowering gets
  its case weights from the switch's probabilities.

`doc/benchmark_log.md` gets the static effects; the timing is still to be
done.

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
`strncasecmp`, `memcmp`, `bcmp` by name, with an external callee of the
right arity returning `i32`) and floating point comparisons, and the
counter-reset pattern of `computeUnlikelySuccessors()`, folding integer
operations.

One LLVM quirk is kept on purpose: `calcFloatingPointHeuristics()` asks
`isTrueWhenEqual()`, which holds only for the unordered predicates, so of
the equalities only `fcmp ueq` is predicted false; `oeq`, as clang emits
it for `==`, is predicted true at 62.5%.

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
