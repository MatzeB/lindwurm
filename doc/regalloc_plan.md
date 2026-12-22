# Register allocation: comparison and proposed next steps

This records the original comparison and proposal. The implemented design,
measurements, and remaining limitations are in [regalloc.md](regalloc.md).
It compares main at `828d35f`, `regy2` at `8d6b388`, and
`regalloc-claude` at `7bbc8c0`.

## What main has

Main uses `regalloc/regalloc.py`, which allocates blocks in reverse postorder,
repairs fixed and tied operands, reconciles edges, and rebuilds SSA links for
restored values. It supports the current block-edge representation, GPR and
XMM spills, and independent verification of allocated register lifetimes.

`regalloc/nextuse.py`, since removed, computed global next-use distances with
loop-exit penalties. But `_compute_next_use_infos()` builds one set of distances from
the start of each block; allocation does not advance those facts past each
use. A value's earliest use can therefore keep affecting victim selection
after that use has passed. Fixed-register hints have the same limited view.
Call-crossing preferences also use a function-wide union of clobbered units,
rather than the clobbers ahead of each particular value.

Neither alternative's implementation is present on main. Both branches use
the old `BlockOperand` representation and need adaptation before integration.

## The alternatives

**regy2** extends the existing allocator with `regalloc/flow.py`. Per-value
events record uses, clobbers and definitions. A cursor advances through them;
global summaries carry distances and fixed-register preferences across blocks.
Preferences propagate through tied operands, and predecessor votes help place
block arguments. This is the better starting direction: it improves decisions
without replacing the machinery that already handles allocation correctness.

There are two reasons to rework its analysis rather than copy it unchanged:

- `summarize()` recursively follows tied results, including when queried from
  the cursor. A constructed chain of 1,200 tied operations raises
  `RecursionError`; repeated suffix traversal also risks excessive work.
- Successor clobbers are unioned, then `_doomed()` treats a matching clobber
  before the next use as an unavoidable future eviction. A clobber on just
  one path is not unavoidable. Eviction before the fork can introduce stores
  and reloads on a path that would have needed neither. The existing clobber
  repair keeps this conservative choice correct, but its cost rationale is
  wrong.

**regalloc-claude** plans allocation on unchanged MIR and applies the plan
afterward. Each failed attempt permanently selects another whole SSA value
to spill and restarts. Parallel moves handle fixed-register, tied-operand and
edge constraints uniformly. Separating planning from mutation is useful, but
spilling a value everywhere to solve one pressure point is too coarse:
the implementation reloads at each use and cannot keep a restored fragment
in a register through a hot region. Repeated whole-function attempts also
increase allocation work. Its x86 entry point configures only GPR allocation
and a single GPR spill class, so it is not a replacement for main's current
GPR/XMM allocator as written.

## Small controlled comparison

To avoid attributing frontend improvements to an allocator, compare both
alternatives on the pre-regy2 pipeline at `d8a53cd`. The planner needed two
API adaptations: the DFS module rename and the new loop-info argument to
`compute_next_uses()`. No allocation decisions were changed. regy2 includes
its associated copy-hook changes. The pre-allocation costs were identical
for all three variants on every case below.

These are the existing frequency-weighted instruction-cost estimates after
allocation, summed over the functions in each file. Lower is better; they
are heuristic units, not measured execution times.

| Input | Shared baseline | regy2 | Planner |
| --- | ---: | ---: | ---: |
| spill | 867 | 867 | 907 |
| spill_branch | 1173 | 1173 | 1226 |
| q2 | 854.909 | 854.159 | 850.316 |
| euclid | 85 | 75 | 85 |
| lea | 17 | 16.5 | 16 |
| ack | 103.75 | 103.75 | 100.5 |
| fib | 105 | 105 | 98 |

All three compiled and executed the two spill programs with their expected
exit code of 210 and N-queens with its expected 92 solutions. The 30 existing
regy2 flow tests passed. These checks establish a useful comparison, not
exhaustive correctness or a general performance ranking.

Main's corresponding spill costs are 850 and 1145, but its pre-allocation
pipeline is different, so that is context rather than evidence about either
allocator alone. Neither alternative fixes the large spill gap in this sample.

## Proposed design

Keep main's allocator, target hooks, edge reconciliation and SSA reconstruction.
Replace its lookahead first, then improve where it splits live ranges. Borrow
the planner's separation of decisions and mutations for individual repairs,
without making a whole SSA value globally spilled.

### 1. Exact local uses and explicit edge transfers

Snapshot original operations and register constraints before allocation.
Use operation identity and an original position table, so inserted moves and
reloads do not shift the analysis. Store ordered use lists per value and
shared clobber events per block. A cursor advances as original operations
are allocated; lookups must not rescan the entire remaining block.

Distinguish instruction reads, clobbers/results, and outgoing-edge transfers.
An edge can read a terminator's result, so it occurs after that result is
defined. Keep liveness and operand protection authoritative: a next-use hint
must never permit overwriting an operand before the instruction reads it.
Reloads and copies query through the allocator's existing original-value map.

Across an edge, translate destination block arguments back to their incoming
values. Record both the imminent transfer obligation and the eventual use of
the destination argument. A phi transfer is not necessarily a real machine
read, but dropping it from liveness or ignoring its required location would
be incorrect. Fixed-register exit arguments remain real ABI obligations.

### 2. Bounded global hints with separate meanings

Use a worklist for CFG summaries and an iterative dependency computation for
tied-result hints. Cache suffix answers; a long chain must neither recurse
on the Python stack nor be expanded again for each allocation query. Cycles
need a conservative, finite fixed point with deterministic tie-breaking.

Keep these facts distinct:

- Next local/remote use, with loop and edge-frequency information.
- Registers that *may* be clobbered before the use: a union over paths.
- Registers that *must* be clobbered before any relevant use: only established
  where every relevant path requires that clobber.
- Profitable fixed-register or tied-result preferences, weighted by expected
  use frequency and the copies needed to satisfy them.

May-clobbers can discourage a choice; they must not make spilling look free.
Initially, only use the unavoidable-eviction preference for an observed
straight-line clobber before the next use. More precise inter-block must
facts can follow separately. Preserve all hard register-unit, fixed-operand,
unspillable-register and call-clobber checks.

### 3. Rank the cost of a live-range fragment

Use the next-use distance as a tie-breaker, not the entire spill decision.
Estimate the additional store, reload or rematerialization work, weighted by
the affected blocks/edges, plus repair copies and any new callee-save cost.
A valid existing stack copy removes the extra-store cost. Cheap
rematerialization competes with reloading. A fixed-register preference should
not evict a useful live value merely to save one move.

The choice should concern the fragment from the pressure point until its next
restoration, rather than all uses of the SSA value. Main already represents
values changing location across edges; retain that capability.

### 4. Restore once around hot loops

After the lookahead change is measured independently, consider keeping a
restored value in a register through a loop. Compare a preheader restore and
the extra loop pressure against the weighted cost of repeated inner restores.
Require a dominating initialized stack copy, or a valid rematerialization,
on every entry. Thread the restored definition through block arguments using
the existing edge-restore SSA machinery. Multiple-entry loops need explicit
edge handling rather than an assumed unique preheader.

Keep this separate from lookahead: otherwise a gain from placement can hide
a regression in victim selection, or vice versa.

## Acceptance criteria

Each stage should preserve main's verifier and execution tests and be compared
against unchanged main on identical scheduled MIR. Add focused cases for a
use already passed, phi transfers, terminator results on edges, repeated
operands and ties, fixed-register collisions, XMM pressure, paths ending in
traps, and a cold clobber beside a hot path without one. Include a tied chain
longer than Python's recursion limit and cyclic CFG summaries.

Track allocation time and memory, static cost, frequency-weighted cost,
spill/reload counts inside loops, and actual benchmark execution separately.
Retain regy2's copy wins, but require demonstrated improvement in spill-heavy
cases before treating the new analysis as a solution to the allocation gap.
