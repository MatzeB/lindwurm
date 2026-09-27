# Experimental two-phase register allocation

`cg_test.py --regalloc=two-phase input.ll` and
`llpc --regalloc=two-phase input.c` select an optional allocator. The default
is `--regalloc=current`. Programmatic callers can set `CGContext.regalloc`
or pass `allocator="two-phase"` to `x86_allocate_registers()`.
`-d regalloc.two_phase` reports pressure-reduction counts; `--regalloc-cost`
uses the existing before/after cost report.

The purpose is to separate two decisions:

1. Which values must leave registers to make the scheduled program feasible?
2. Which physical registers and copies should implement that feasible program?

The boundary is actual scheduled SSA MIR containing spills and reloads, with
no assignments to flexible values. Assignment does not choose pressure spills
and does not fall back to the existing allocator. An unsupported case raises
an error. A stack temporary used to serialize a register permutation is a
separate mechanical issue: it does not change register residency decisions.

## Reading libfirm

The source studied was `ir/be/` in the local libfirm checkout at commit
`114012d1d`, particularly:

- `bespillbelady.c`: block entry/end working sets, next-use displacement,
  rematerialization bonuses, loop handling, and edge reconciliation.
- `beprefalloc.c`: register preferences, phi congruences, constrained matching,
  register permutations, block traversal, and assignment after spilling.
- `bespillutil.c`: preparation of constrained lifetimes, spill/reload
  materialization, and SSA repair.

Belady's local decision retains values with nearer next uses and evicts a
value whose next use is farthest away. Its optimality as a cache replacement
rule assumes a fixed request sequence and uniform locations/costs. That is
not a global optimality claim for a CFG with branches, loops, rematerialization,
constrained instructions, and different spill costs.

Libfirm extends the local rule with predecessor working sets and phi
translation. At a join it favors values already resident on incoming edges;
loop handling distinguishes reads inside the loop from reads beyond its exit.
Border repair reconciles the sets. Spill materialization and SSA reconstruction
then expose the shortened live ranges to assignment.

Preference allocation starts with that pressure bound. It propagates
frequency-weighted preferences from register constraints and affinities,
forms congruence classes, and uses constrained matching where simple choices
are insufficient. Copies and permutations solve location conflicts. Preparation
of constrained lifetimes is essential: counting live values alone does not
account for destructive inputs, duplicate fixed reads, or call clobbers.

This implementation adapts that separation and those constraint concepts. It
is not a line-for-line port or a complete implementation of libfirm's heuristics.

## First phase: pressure reduction

`regalloc/belady.py` implements a conservative starting point:

Unused flexible block arguments are removed first, cascading through their
incoming operands. Their dead edge transfers would otherwise consume registers
in predecessors. ABI arguments are retained.

1. Compute fresh liveness, including closed SCCs and blocks without successors.
2. Check all block entries before checking instructions. Otherwise a predecessor
   can accumulate reloads for an already overfull set of destination arguments.
3. At an infeasible point, choose an original spillable value with the farthest
   next instruction read in that block. Uses beyond the block rank last;
   operand-free rematerialization breaks equal-distance ties before stable
   definition order. This is a local heuristic, not libfirm's loop-aware
   inter-block next-use analysis.
4. Split that value's entire lifetime. Ordinary definitions receive a store;
   each consuming instruction or edge gets one reload shared by that use's
   duplicate operands. Eligible constants are recreated instead.
5. Recompute and repeat until the shared feasibility checker accepts every
   entry and instruction.

The candidate set is fixed before rewriting. Each unsuccessful iteration
removes one candidate. Newly created reloads and their short-lived results
cannot themselves be selected, so there are at most S rewrites for S initial
candidates. Unsatisfiable hard constraints are reported instead of retried
indefinitely. Unspillable flags remain the scheduler's responsibility.

An entry ABI argument is stored at the top of the entry block and retains
its ABI definition. A flexible argument in another block is demoted: incoming
edges store into an incoming slot, and the block copies that slot to a separate
local slot before ordinary instructions. All body reloads read the local slot.
This prevents cyclic phi transfers from overwriting one another's old values.
It also works for self edges and values carried through nested loops. The
extra slot and load/store pair are deliberate costs of this initial version;
coalescing them needs interference and parallel-transfer reasoning.

Stores/reloads consume the frame token and remain in scheduled order, as in
the current allocator. This token does not order accesses to individual spill
slots. Running scheduling again would require memory dependencies. No SSA
construction helper is needed here: rewritten uses name their actual reload,
and demoted arguments lose their incoming operands after their uses are fixed.

## Shared feasibility model

`regalloc/preference.py` models reads and writes separately:

- Live-through values can use compatible copy registers but must avoid
  clobbers and fixed outputs.
- A live destructive operand gets a separate read location for its tied
  result. Fixed input occurrences may also need copies; identical fixed reads
  share a location.
- Dying inputs can share registers with outputs. All outputs, including
  otherwise unused ones, occupy locations at the write boundary.
- Tied reads are restricted to compatible result locations and exclude other
  fixed outputs. Post-read matching checks results against live-throughs.
- Fixed ABI exit locations are imposed at the terminator. Restoring a saved
  register must not overwrite an indirect tail-call target.

A deterministic augmenting-path matcher supplies feasibility witnesses. The
read assignment is followed by an output assignment. This is not a general
constraint solver: difficult overlapping classes can require a different read
matching before the outputs become feasible. The present x86 use is whole
GPR/XMM registers with fixed flags, not packed subregister allocation. The
same deterministic check is used in both phases; if a preferred assignment
fails, assignment tries the unweighted feasibility witness before reporting a
broken phase boundary.

## Second phase: preferences, copies, and assignment

`regalloc/preference.py` makes cross-block register values explicit as block
parameters, preserving state and reserved-register dependencies. Each block
can then choose its own register locations. No allocator-private origin map
is needed to understand the final MIR.

Block entry choices prefer registers already assigned to incoming operands;
only incoming operands with known registers can vote. Instruction choices
prefer current locations. Fixed reads, ties, and clobbers remain hard constraints. Live-through
relocations update the current local definition; operands and outgoing edges
are rewritten to those definitions. These preferences are intentionally much
simpler than libfirm's weighted cost matrix and congruence classes.

### Allocation order

`regalloc/order.py` adapts libfirm's `determine_block_order()`. RPO is an
intermediate scoring order, not the final assignment walk:

1. In RPO, score each block as its frequency plus the accumulated scores of
   its earlier-RPO incoming predecessors. Self edges and later predecessors
   are excluded, so cycles cannot feed their scores back into themselves.
2. Consider blocks in descending score order. For each unvisited block, walk
   backward through the predecessor with the highest accumulated score until
   reaching a visited block or a block with no eligible predecessor.
3. Emit that chain in reverse, putting its predecessors before its consumers.
   Repeat until all reachable blocks have been placed. Unreachable blocks,
   including an unreachable ABI exit, follow in storage order.

Unlike plain RPO, this can place a join before a colder predecessor. The
preferred predecessor has already supplied its register choices, letting the
join favor that path's transfers. Scores are cumulative, not just the blocks'
own frequencies. Ties use stable RPO and incoming-edge order. Closed-loop
frequencies use the usual finite cap; score accumulation saturates at the
largest finite float. After frequency analysis, ordering costs O(V log V + E)
time and O(V + E) space. Only assignment traversal changes; neither the CFG nor
the function's block list is reordered.

The inspected libfirm revision appears to have a typo in predecessor
selection: it compares `info->costs` (the current block) rather than
`pred_info->costs`, effectively selecting the first eligible predecessor.
This adaptation follows the stated highest-predecessor-score intent, and a
regression test makes the hotter predecessor the second incoming edge.

### Edge transfers

After all block assignments are known, including backedges, incoming operands
are reconciled with destination registers. Transfers on branching edges get
a dedicated block. Parallel copy serialization handles fan-out, free scratch
registers, two-register target swaps, and cycles needing a stack temporary.
All generated definitions have physical assignments and ordinary SSA uses.
The standard MIR verifier therefore checks both dominance and physical
lifetimes, and printed/parsed MIR retains the complete allocation.

### Parallel transfers versus libfirm Perm nodes

`parallel_moves()` receives a temporary list of `Move(key, source,
destination)` requests, representing simultaneous assignments, including
fan-out. It immediately emits ordinary copies, swaps, or cycle temporaries.
There is no persistent multi-result `Perm` operation in MIR. Identity
transfers disappear, and assignment preferences prevent some copies, but
neither step retargets earlier definitions after the transfer is chosen.

Libfirm keeps `Perm` nodes until `belower.c`. Before decomposing them,
`push_through_perm()` moves a permutation backward across suitable scheduled
instructions, rewrites their inputs through the permutation, and assigns
their results directly to the permutation's output registers. This commonly
absorbs reload cascades at block ends. It also simplifies preceding copies
to avoid moving a value out and back. Constraints and operand deaths limit
movement so it does not increase pressure across the permutation.

That optimization is not implemented here. Edge-move hoisting only changes
where already serialized transfers execute. To add equivalent behavior, keep
parallel transfers explicit until assignment is complete, optimize them with
register-unit liveness and operand/result constraints, and serialize afterward.
An explicit MIR pseudo would make this intermediate form inspectable; deferred
allocator transfer bundles could also work if they expose their simultaneous
reads and writes. Retargeting must preserve ties, fixed registers, clobbers,
subregister aliases, other uses of each definition, and memory state ordering.

## Complexity and limits

Let S be the initial spill-candidate count, N the number of instructions and
edge operands after rewriting, P the number of roles in one matching, and R
the number of candidate physical registers. Liveness is a monotone CFG
worklist computation over value sets. Each of at most S+1 pressure scans
recomputes it and checks entries/instructions. The current straightforward
matcher has a conservative O(P^3 R) bound: augmenting searches try candidate
registers and scan current owners for conflicts. P and R are small once
pressure is bounded, but an initially overfull block can be larger.

Working memory includes snapshots of live sets after every instruction,
O(N times maximum live-set size), plus liveness and the growing MIR. This is
not yet a production compile-time improvement over the current allocator.
There is no allocation retry after assignment and no exponential allocation
search. The spill budget is structural, rather than a wall-clock timeout.
Additional practical limits could stop before mutating MIR or use a cloned
function for a fallback; silently falling back on partially rewritten MIR
would obscure bugs in the phase boundary.

Explicit live-in parameters can add one argument per live value per block.
Whole-value splitting and two slots per demoted phi can substantially increase
memory traffic and frame size. This option establishes a usable experimental
baseline, not a performance recommendation.

Invoke/unwind edges are rejected before mutation. Their call results exist
only after the terminator, and landing-pad fixed arguments arrive from the
unwinder; ordinary edge insertion rules are insufficient. Tail calls, normal
calls, returns, branches, and closed cycles use the ordinary supported paths.

## Next steps toward libfirm

1. Replace whole-value splitting with RPO working sets. Reuse the immutable
   CFG/next-use information in `regalloc/flow.py`; translate successor arguments
   and preserve local reloads until displacement instead of reloading each use.
2. Record block end sets and repair borders, then place stores at actual
   displacements or cheaper dominating points. Keep a checkable pressure bound
   before assignment, including constraint-induced copies.
3. Coalesce noninterfering phi spill slots and explicitly schedule parallel
   memory transfers. Remove the conservative incoming/local slot distinction
   only once cyclic transfers remain correct.
4. Add frequency-weighted register preferences and phi/copy affinities, and
   minimum-cost matching. Current-location and predecessor votes provide a
   starting point, not the full libfirm model.
5. Fold eligible reloads into target memory operands between phases. Preserve
   state dependencies and recompute pressure after folding.
6. Defer parallel-copy serialization and adapt `push_through_perm()` to absorb
   transfers into preceding definitions, especially reloads.
7. Add unwind-aware placement, then profile compilation and compare benchmark
   execution separately from instruction/spill cost estimates.

Native tests cover overfull GPR/XMM phi rotations, nested-loop verification,
fixed division/shift operands, live tied values, duplicated call arguments,
call clobbers, and tail calls. Further checks cover exhaustive small matching
problems, closed cycles, and serialization without allocator state. Results
and performance measurements belong in the benchmark log, not this design
outline.
