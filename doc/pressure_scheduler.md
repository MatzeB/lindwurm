# The x86 pressure scheduler

After the [normal scheduler](scheduling.md#the-algorithm) produces a legal
order, `scheduler/pressure.py` searches for a better one. For background
see the [research notes](scheduling_research.md). To run the default
search explicitly or compare schedules, use

```sh
uv run python cg_test.py --scheduler=pressure --register-pressure test/inputs/queens.ll
uv run python scripts/schedule_compare.py test/inputs/queens.ll test/inputs/euclid.ll
```

`--scheduler=current` skips the pressure search. The allocator
consumes either schedule. CSV comparisons run independent parses through the
canonical pipeline and report per-bank maxima and post-allocation
instruction-cost estimates.
Errors stay explicit; `--strict` fails on an unsuccessful comparison. This tool
does not time generated programs or report costs as cycles.

## Scope and status

The ordering engine uses an explicit dependency DAG, live-value frontier,
register-footprint evaluator, and deterministic bounded search. It changes
only `Block.operations` order. It never moves an operation to another block,
changes an operand or outgoing edge, inserts a spill, or changes a phi.

The pressure scheduler runs the normal scheduler once to obtain a valid order
and normalize unspillable lifetimes. That resulting order is the incumbent and
fallback. This keeps the existing flag-recomputation machinery outside search:
all candidates contain exactly the same instructions. It also means the
search measures improvements on that normalized operation set, not an
optimum over every possible flag-repair strategy. A future independent
normalization entry point can remove the need to run the old ordering heuristic.

Implemented now:

- Bottom-up list scheduling with actual liveness and bank demand.
- A second, bounded beam search for small blocks.
- Adaptive retries with wider beams for blocks that still exceed
  register-bank capacity, within a per-block evaluation budget of their
  own. See [adaptive pressure retry](#adaptive-pressure-retry) for
  eligibility, acceptance and fallback rules.
- A componentwise peak-pressure acceptance guard, which binds above
  capacity, and a complete-order fallback.
- Exact dependency and unspillable-lifetime constraints, including reserved
  stack/frame pointer lifetimes.
- An exhaustive small-DAG test oracle and executable allocation stress tests.

Top-down/converging scheduling, source clustering, timing/resource models,
allocation feedback and larger exact solvers are follow-up experiments. The
engine optimizes register pressure; it does not claim to model processor
cycles or globally optimal allocation.

## Semantic dependency graph

Create one node per scheduled operation, preserving its original index for
stable decisions. Keep `UNSCHEDULED` bookkeeping at the front. Add producer to
consumer edges for every same-block operand, including state and
anti-dependency operands. Deduplicate edges. An operand defined in another
block is an available input, not a node that can be scheduled locally.

The terminator follows every other scheduled operation. Values passed on block
edges must be defined before the terminator, except that a terminator can
produce an edge's value itself. Do not turn that case into a self-dependency:
invoke results are a concrete example. Edge operands remain uses after the
terminator's results; they are not added to its ordinary input live set.

This handles memory order through the existing state chain. The scheduler
neither invents memory-independence facts nor relaxes state dependencies.
Likewise, a call can move relative to independent pure arithmetic when the DAG
permits it, but the pressure calculation charges the call's clobbers.

The existing loop-carried reuse edges are not copied into this new DAG. The
original order remains an available candidate, and real overlap contributes to
pressure/area. This lets search explore other reuse tradeoffs. Explicit weak
preferences for phi and copy affinities remain a possible improvement.

## Boundary facts

Compute function-wide SSA liveness once on the valid input order. Reordering
inside blocks preserves the block definitions, external uses and CFG, so these
boundary facts stay valid throughout search, and for the clustering of
requested pairs before and after it: rebasing a read (`RebaseRead`) swaps two
values of the same block and changes no boundary either.

Initialize each block from `live_out`, which includes outgoing edge values and
values demanded by successors. Values merely passing through a block, which
no local operation reads or defines, are left out unless they are tracked
unspillable registers: their next read lies beyond the block, so the
allocator gives up their registers first, storing them once in front of the
block or, for callee-saved values, once in the prologue, and constants are
rematerialized where they are read. Counted, they raise every point of the
block by the same amount, and in a loop holding the callee-saved values and
hoisted constants of the function this showed as excess where allocation
needed no spill. The excess terms rank ahead of copies, so that fictitious
excess decided between orders that differ in copies. Closed cycles and
blocks ending in traps use the same liveness analysis as allocation.
ARBITRARY values are excluded; they carry no defined bits and need no
preserved location.

For a bottom-up candidate operation `i`, with suffix live set `L`:

```text
T       = L minus definitions(i)
Lbefore = T union register_uses(i)
```

State values constrain the DAG but do not occupy a pressure bank. Definitions
include dead register results: they may not enter `L`, but their writes still
occupy locations while `i` executes.

The search stores sets as Python integer bitsets, with independent masks for
GPR, XMM and tracked unspillable values. Distinct SSA values remain distinct;
register-unit aliases only affect physical constraints and occupancy.

## One pressure definition for reports and search

Use `analysis.register_pressure.instruction_pressure(bank, operation, L)` for
the instruction demand `P_b(i)`, including local fixed constraints, dying-input
reuse, ties, dead outputs and clobbers. Its detailed model and limitations are
in [register_pressure.md](register_pressure.md).

A performance shortcut preserves the same calculation: the operation-local
footprint depends only on which *operands* survive across the instruction.
Cache that footprint by operation, bank and crossing-operand subset. Add the
popcount of unrelated crossing values separately. This avoids repeating
constraint matching for every possible live frontier.

This is still a bank-pressure model. Compatible local matchings do not prove a
consistent physical assignment, particularly for interacting restricted register
domains. It must not be used to skip allocation or MIR register verification.

Examples that must survive any future optimization of the evaluator:

- EAX input and EDX output consume two GPRs even when the input dies.
- EAX and RAX aliases do not count twice for one location.
- A call that clobbers every XMM register, with one XMM value crossing, demands
  more than the XMM capacity.
- A call result in a clobbered return register does not add another copy of that
  location to the clobber footprint.
- A tied input that also survives needs a preserved value and a destructive
  working copy.
- A GPR pressure improvement cannot conceal an XMM pressure regression.

## Unspillable and reserved-register legality

A data-dependency DAG alone permits schedules that destroy flags before their
readers. Physical lifetimes therefore have a separate legality test.

Moving backward across candidate `i`, remove its definitions from the pending
live set. Reject `i` if it writes/clobbers any remaining live unspillable value.
Then add its reads and reject the candidate if two different live values need
overlapping unspillable register units. An instruction reading old flags and
writing new flags works naturally: remove the new definition before adding the
old read. Aliases are checked through register units.

The x86 adapter tracks EFLAGS, RSP, and RBP when the frame pointer is reserved.
RSP is excluded from allocatable GPR pressure, but its old value cannot remain
live across a stack adjustment. Omitting it from the legality model permits
incorrect orders in dynamic-alloca code. Reservation and pressure membership
are different questions.

The initial flag normalization leaves a legal incumbent. Search can still
reach a partial order from which no legal continuation is possible; discard
that state. If all states die, retain the incumbent. Do not repair flags inside
a speculative state: insertion and rewriting would change the graph and make
pressure comparisons incomparable. Cross-block flag normalization continues to
belong to the existing correctness machinery; the new ordering phase stays
strictly inside one block.

## Objective

For each bank `b`, let `C_b` be capacity and `P_b(i)` instruction demand.
The exit boundary also contributes to peak pressure. Record:

```text
peak_b       = max_i P_b(i)
peak_excess  = sum_b max(0, peak_b - C_b)
excess_area  = sum_i sum_b max(0, P_b(i) - C_b)
live_area    = sum_i sum_b |Lbefore(i) intersect bank_b|
```

`live_area` uses instruction-boundary intervals. It is an interval-length
surrogate with a specified endpoint convention. Clobbers and dead definitions
contribute to demand/excess, but are not fictitious live SSA intervals.
The area sums exclude `NO_CODE` operations such as `StateJoin`: they retain
their dependency edges and live-set pressure, but contribute no execution
interval. Search budgets still count these DAG nodes.

The search ranks partial schedules by this lexicographic key:

```text
(peak_excess, carried_copies, adjacency_misses, excess_area, sum_b peak_b,
 live_area, unspillable_area, tied_copies + call_crossed)
```

and complete ones, the incumbent among them, by

```text
(peak_excess, carried_copies, adjacency_misses, excess_area,
 tied_copies + call_crossed,
 sum_b peak_b, live_area, unspillable_area)
```

`adjacency_misses` counts requested pairs (macro fusion) left apart.
`unspillable_area` counts live tracked-unspillable values at instruction
boundaries; it prefers shorter fixed-register lifetimes after the pressure
metrics tie. `tied_copies` counts tied inputs that outlive their instruction
and that no dying input can be commuted with: each is a copy the allocator
inserts. `call_crossed` counts the values of a bank that some operation
clobbers which live past such an operation: each takes a callee-saved
register or a spill, once, however many calls it lives across.
`carried_copies` counts the values a block passes along an edge as the
next value of an argument it reads (a loop-carried value, the edges of a
split back edge included, and the edges into a loop header from the rest of
its loop) that cannot take the old value's register: the
old value is still live where the new one is defined, or a value defined
between the old value's last read and that definition lives across it and
can take the register first. Each costs a copy on the edge. The search
follows each such value upward from its definition until the old value's
last read, with the values that live across the definition as the
competitors to watch. Such a copy executes on every iteration, so it ranks
ahead of a separated pair, which costs one fused decode; the clustering of
requested pairs before and after the search never adds one either. The
first five components form the cost key. A peak below capacity costs nothing in a
finished schedule, a copy costs an instruction; in a partial one the peak still predicts excess to come,
and ranking copies ahead of it there loses schedules without excess.
All exact ties retain stable input-derived order; a complete tie with the
incumbent keeps the incumbent.

In addition, every accepted candidate satisfies
`candidate.peak_b <= max(incumbent.peak_b, C_b)` for each bank separately.
This guard prevents a summed score from exchanging an XMM regression for a
GPR improvement. It is intentionally conservative: a profitable cross-bank
tradeoff above capacity may be rejected. The componentwise bound keeps
comparisons interpretable. Within capacity it does not bind: a peak there
costs no spill, as the final key says itself where it ranks copies ahead of
peaks. Bound by the incumbent's peak alone, a block whose scalar values
feed vector ones could not hold more of them as vectors, whatever room the
vector bank had, and a greedy run that met a single such step ended in a
dead end and returned nothing.

This ordering is a hypothesis, not a calibrated spill-cost model. It can prefer
less ILP even below capacity, and cannot predict every allocation copy: a
competitor for a loop-carried register is only a candidate, which the
allocator may place elsewhere. Keep those
limitations visible in evaluation. Later experiments should compare peak-only,
area-only, capacity-threshold and latency-aware variants on identical input DAGs.

## Search and effort limits

A block in which every operation reads a result of the one in front of it, or
is the terminator, has one legal order and is not searched; no dependency
graph is built for it. Nor is one built to cluster the requested pairs of a
block that has them adjacent already.

A ready node has no unscheduled successors. The graph has its edges in both
directions, as a bitset of successors and one of predecessors per node. The
ready set, also a bitset, starts with the nodes without successors; placing a
node takes it out and adds those of its predecessors that have no other
unscheduled successor. Only the states kept in the beam get their new ready
set, the candidates that drop out never do. Ready nodes are tried from the
last of the input order to the first. For each candidate, compute legality,
the next live frontier, and cumulative objective. Start with the incumbent as a
complete valid answer. Perform a width-one greedy run, then a beam run when the
block is small enough. Compare their complete answers against the incumbent.
Beam search is not guaranteed to beat greedy, which is why both answers are
retained.

The tunable `PressureScheduleOptions` defaults are:

| Limit | Default value |
| --- | ---: |
| Beam width | 4 |
| Largest beam-search block | 48 operations |
| Largest block searched at all | 512 operations |
| Legal ready candidates considered per state | 32 |
| Wider retry beam | 16 states |
| Retry beams of a block beyond the beam-search size | 4, then 16 states |
| Candidate evaluations per ordinary search | 20,000 |
| Candidate evaluations of a block's retries together | 100,000 |
| Orders tried per block by moving work in front of a call | 64 |

These are engineering budgets, not empirically established best values.
Ordinary searches retain their independent per-run limits, and the retries
of a block share theirs. Larger searched blocks use greedy only unless they
are retried; oversized blocks keep
the input order. Hitting a budget retains a complete answer, never a partial
schedule. Compile-time decisions use work counts, not elapsed wall time, so
machine load cannot change generated code.

At a fixed search depth, retain the best beam states. Histories with the same
remaining-node set and live frontier can be pruned by componentwise dominance
of bank peaks and additive areas. Do not merge histories merely because their
current scalar scores tie: future maxima can erase a current peak advantage.
Beam-width and ready-list truncation are heuristic pruning and make no
optimality claim.

The work of a step is a pass over the ready nodes and the predecessors of the
placed one; histories are shared lists (`_Order`). Bitsets and cached footprints
reduce constants; the size/work caps bound pathological effort. Loop-carried
values are found from the uses of the block's results, not from its edges: the
header of a large dispatch loop has thousands of edges and few such values.
Reports from `schedule_pressure()` include
changed/considered blocks, candidate evaluations and fallback counts (dead
ends, exhausted budgets, oversized blocks); `cg_test.py --register-pressure`
prints them per function.

### Adaptive pressure retry

The ordinary greedy search and narrow beam run first. A block whose best
complete order fits both register banks keeps that result. For a block of
at most `beam_max_operations` operations, still over capacity and without
bank clobbers, the scheduler can restart from the original frontier with
`retry_beam_width` candidates. The defaults are 48 operations and widths
four and sixteen. `retry_beam_width=0` disables this additional search.
A longer block, which the narrow beam leaves to the greedy run, restarts
with each of `large_retry_beam_widths` in turn while excess remains, four
and then sixteen candidates by default; none disables that.
Clobbering blocks keep the ordinary path: a call can force excess even when
its order is already satisfactory. So do blocks whose excess is that of
their exit, the values that leave them: every order has it.

The retry uses the existing dependency graph, liveness, ties, pressure
footprint cache and unspillable checks. It changes operation order only.
Restarting is necessary because widening the surviving narrow beam cannot
recover paths already pruned. The ordinary winner is the retry's complete
incumbent and componentwise bank-peak bound. A new result must strictly
reduce excess pressure without adding predicted copies, loop-carried copies
or fusion separation. A lower live area alone is insufficient.

The retries of a block share `retry_max_evaluations`, 100,000 candidate
evaluations by default, apart from the ordinary searches' own limits. The
bounded call-hoisting search is separate. Exhaustion or an incomplete order
retains the incumbent. Blocks beyond `max_operations` keep the input order.

`PressureScheduleStatistics` reports retry blocks, accepted improvements and
evaluations, alongside the existing counters. Decisions depend on stable
operation indices and scores, with the input order breaking ties. A wider
search does not prove a better physical assignment or faster execution;
the allocation-visible regression ledger, compile-time comparison and
measured results belong in `doc/regalloc_ideas.md` and
`doc/benchmark_log.md`.

A changed local order can alter register homes on other paths of the
function. An unchanged predecessor order can then need extra restores at a
join. Inspect those transitions alongside the pressure winner, including
paths with zero executions in the measured input. Preserving the ordinary
schedule of a healthy block does not promise identical allocated code for
that block after another block changes.

## Copy costs in practice

A tied input that is still live after its instruction costs a copy: the
allocator keeps the value and overwrites a duplicate. Its demand already
counts that duplicate's register, but a register below capacity is free and a
copy is an instruction, so the scheduler also counts these copies. An input
the allocator can commute into the tied position (`CommutationInfo`, from the
target's `can_commute`) costs none when it dies there. The count decides
between complete schedules right after the excess pressure terms, ahead of
the summed peaks; while the search ranks partial schedules it comes last,
since a peak below capacity there still predicts the excess the rest of the
block may add. In Misc/flops-7's loop, an FMA (`vfmadd213sd`) overwrites x,
which two shuffles also read: ahead of them it lowers the peak by one, below
capacity, and costs a `vmovaps` per unrolled copy, so the order with the
shuffles first, which the normal scheduler gives, stays
(`test/x86/schedule/pressure_tied_input.mi`).

### Moving work across a call

A value of a bank that a call clobbers and that lives across the call takes
a callee-saved register, saved and restored, or a stack slot. The demand at
the call counts the clobbered registers, so such values show as excess only
once they outnumber the callee-saved registers; below that the scheduler
counts them as well, together with the copies: each value once, however
many calls it lives across, since a callee-saved register is saved once and
a spilled value is stored once. The search
cannot find most of the orders that need fewer: it builds a schedule from
the bottom and places work behind a call while the call itself is still
unscheduled, and it sees what crossing the call costs only when it reaches
the call. After the search, every call therefore gets a second look: work
behind it moves in front of it, together with whatever it needs from behind
the call, where one of its inputs from in front of the call dies there and
the complete schedule needs fewer spills, copies or saved values; lower
peaks alone do not keep a move. In Prolangs-C++/life's `grass::next`
the comparison of two loaded counts and the `cmov` selecting a vtable go in
front of `operator new`, and the selected pointer crosses it instead of
both counts (`test/x86/schedule/pressure_call_crossing.mi`).

### Back-edge copies

A loop-carried value whose next value cannot take its register costs a copy
on the back edge, which the normal scheduler avoids by reading the old value
first ([loop-carried values](scheduling.md#loop-carried-values)). The pressure scheduler counts these
copies too: where the new value is defined while the old one is still live,
and where something defined after the old value's last read lives across
the new value's definition and can take its register first. In
`ZSTD_XXH64` each of four lanes adds its product to its accumulator, rotates
the sum and multiplies it again for the next round, and the rotated sum is
also read after the loop. Computing all four rotations before the four
multiplications leaves each rotation in the register an accumulator freed,
and every back edge then needs four copies; lane by lane, as the normal
scheduler orders it, the new accumulators take their old registers
(`test/x86/schedule/pressure_loop_carried.mi`). Values that pass through a
block unread do not count as its pressure: the allocator gives up their
registers first, and counted they made that loop look overfull, so that
the excess terms, which rank ahead of copies, chose the grouped order.
The header of a rotated loop counts as well when it computes the next
value that the rest of the loop carries to the back edge, as
`Misc/mandel-2`'s iteration counter: `cmp` of the old counter, then the
`lea` of the next one. Moving the `lea` in front would fuse `cmp` with
its branch, but that saves one decode where the copy costs an instruction
on every iteration, so these copies rank ahead of fusion, and the
clustering of fusion pairs keeps an order that avoids one.

## Tried and dropped

Wider beams for short blocks, 64 and 256 states after the retry's 16,
lower the modelled excess of a few blocks at a large share of the search's
work, and no executed instruction count moved. The measurements of this and
of the capacity bound and the retries of long blocks are in
`doc/benchmark_log.md`.

## Exact oracle and validation

The unit oracle enumerates all topological orders of small interchangeable-bank
DAGs and computes interval pressure independently of the implementation. With a
sufficiently wide beam and work budget, compare the optimum against the new
scheduler. This catches graph, last-use and dead-write errors. It does not prove
optimality of the default beam settings or the full x86 footprint relaxation.

Additional tests cover mixed banks, fixed endpoints, EFLAGS lifetimes,
terminator-defined edge values, and budget/size fallbacks. End-to-end tests run
both allocators, including narrow arithmetic, loops, dynamic allocas and invokes.
The existing GPR/XMM permutation stress test now executes generated code under
both scheduling modes and both allocators.

For future exact search, use a down-set/up-set node mask and retain a Pareto
frontier of peak vectors plus accumulated areas. Add state to the key whenever
a timing model, affinity heuristic or other feature makes future cost depend on
history. Keep solver timeouts separate from proven optima. An optional CP-SAT
oracle can later handle larger blocks offline without adding a runtime compiler
dependency.

## Evaluation and next decisions

Compare schedules at three levels:

1. Before allocation: per-block bank peaks, excess/area, ordering decisions and
   time spent scheduling. Function maxima can hide improvements behind a call's
   unavoidable full-bank footprint, so preserve block data.
2. After allocation: emitted copies, spills/reloads, static and frequency-weighted
   costs under each allocator, and verification/assembly success. Keep both
   allocator results; the ordering interacts with their different choices.
3. Actual execution: correctness and pinned runtime measurements averaged over
   code positions using the benchmark infrastructure. Timing runs should be
   isolated from test/compilation workloads. Use LLVM MCA for diagnostics, with
   a specified CPU, and never equate hardware rename registers with GPR/XMM
   architectural capacity.

Use the current scheduler as the control. Include shared-source DAGs, long
independent chains, division, variable shifts, calls, mixed scalar/vector work,
loop-carried phis, dynamic stacks, and irreducible or nonterminating CFGs. Record
failures and cost regressions as well as improvements. Store dated results with
the measured revision and working-tree source hashes in `benchmark_log.md` and
artifacts under `build/`; keep results out of this design document.

The next algorithm experiments, in priority order, are:

- Source-sharing and phi-copy preferences, evaluated independently (tied
  copies are counted, see "Objective").
- A top-down candidate using remaining-use counts, compared as a separate
  complete schedule before considering a converging implementation.
- Adaptive effort based on actual excess pressure and ready-set width; hotness
  can direct work without moving instructions between blocks.
- Operand-latency and resource hooks, initially diagnostic. The unweighted
  critical-path length of a dependency DAG does not change with its topological
  order and cannot by itself judge the timing of a completed schedule.
- Allocation feedback for the few highest-cost functions; this may reject
  pressure improvements that create copies or interfere with later combines.

Default promotion requires measured post-allocation and execution improvements
with acceptable compile time. Passing a pressure guard alone is insufficient.
