# Pressure scheduler: design and implementation

The research supporting this design is in
[scheduling_research.md](scheduling_research.md). The implementation is
`scheduler/pressure.py`, selected by default and explicitly with:

```sh
uv run python cg_test.py --scheduler=pressure --register-pressure test/inputs/queens.ll
uv run python scripts/schedule_compare.py test/inputs/queens.ll test/inputs/euclid.ll
```

`--scheduler=current` keeps the normal scheduler's order. The allocator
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
- An adaptive wider retry for short blocks that still exceed register-bank
  capacity, within the remaining per-block evaluation budget. See
  [scheduling.md](scheduling.md#adaptive-pressure-retry) for eligibility,
  acceptance and fallback rules.
- A componentwise peak-pressure acceptance guard and a complete-order fallback.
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
boundary facts stay valid throughout search.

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
`candidate.peak_b <= incumbent.peak_b` for each bank separately. This guard
prevents a summed score from exchanging an XMM regression for a GPR improvement.
It is intentionally conservative: a profitable cross-bank tradeoff may be
rejected. The componentwise bound keeps comparisons interpretable. It also
rejects a higher peak in a bank that still fits; the `capacity-bound`
experiment ("Experiments") lifts that part.

This ordering is a hypothesis, not a calibrated spill-cost model. It can prefer
less ILP even below capacity, and cannot predict every allocation copy: a
competitor for a loop-carried register is only a candidate, which the
allocator may place elsewhere. Keep those
limitations visible in evaluation. Later experiments should compare peak-only,
area-only, capacity-threshold and latency-aware variants on identical input DAGs.

## Search and effort limits

A ready node has no unscheduled successors. For each candidate, compute legality,
the next live frontier, and cumulative objective. Start with the incumbent as a
complete valid answer. Perform a width-one greedy run, then a beam run when the
block is small enough. Compare their complete answers against the incumbent.
Beam search is not guaranteed to beat greedy, which is why both answers are
retained. Short, still-over-capacity blocks without bank clobbers can retry
with the wider beam, within the ordinary searches' remaining work allowance.
The better one then gets a pass over its calls: work behind a call
that, with its predecessors behind the call, does not depend on it and in
which an input from in front of the call dies moves in front of the call,
kept where the cost key of the complete schedule improves
(`_hoist_above_calls()`). Lower peaks alone do not keep a move: a value
that lives across a call is stored and reloaded whatever the peak.

The tunable `PressureScheduleOptions` defaults are:

| Limit | Default value |
| --- | ---: |
| Beam width | 4 |
| Largest beam-search block | 48 operations |
| Largest block searched at all | 512 operations |
| Legal ready candidates considered per state | 32 |
| Wider retry beam | 16 states |
| Candidate evaluations per ordinary search | 20,000 |
| Ordinary searches plus wider retry, when eligible | 20,000 evaluations |
| Orders tried per block by moving work in front of a call | 64 |

These are engineering budgets, not empirically established best values.
Ordinary searches retain their independent per-run limits. At the default
small-block and beam sizes, both fit within the shared allowance; the wider
retry receives only what remains. Custom settings that exhaust the allowance
leave no retry work. Larger searched blocks use greedy only; oversized blocks keep
the input order. Hitting a budget retains a complete answer, never a partial
schedule. Compile-time decisions use work counts, not elapsed wall time, so
machine load cannot change generated code.

At a fixed search depth, retain the best beam states. Histories with the same
remaining-node set and live frontier can be pruned by componentwise dominance
of bank peaks and additive areas. Do not merge histories merely because their
current scalar scores tie: future maxima can erase a current peak advantage.
Beam-width and ready-list truncation are heuristic pruning and make no
optimality claim.

Ready-list scanning and tuple history copying are presently quadratic in block
size in the worst case even with fixed beam width. Bitsets and cached footprints
reduce constants; the size/work caps bound pathological effort. A production
replacement should add incremental ready sets and value-to-user updates after
profiling shows where time goes. Reports from `schedule_pressure()` include
changed/considered blocks, candidate evaluations and fallback counts (dead
ends, exhausted budgets, oversized blocks); `cg_test.py --register-pressure`
prints them per function.

## Experiments

`cg_test.py --schedule-experiment NAME` (`SCHEDULE_EXPERIMENTS`,
`experiment_options()`) enables default-off alternatives of the search; the
option may be repeated. Each sets fields of `PressureScheduleOptions`, and
with none the schedules are those of the defaults above. Their measurements
are in `doc/benchmark_log.md`.

- **`capacity-bound`** (`capacity_peak_bound`). The componentwise guard
  compares a candidate's peak with `max(incumbent.peak_b, C_b)` in place of
  `incumbent.peak_b`. The guard exists to keep one bank's improvement from
  costing another bank spills, and a peak within capacity costs none: the
  final key says so itself, where it ranks copies ahead of peaks. With the
  strict guard a block whose scalar values feed vector ones cannot hold more
  of them as vectors, whatever room the vector bank has, and a greedy run
  that meets a single such step ends in a dead end and returns nothing.
  Above capacity the bound is the incumbent's peak as before, so the trade
  the guard was written against stays excluded.
- **`large-retry`** (`large_retry_beam_widths`, 4 and 16 states). A block
  of more than `beam_max_operations` operations has only the greedy run;
  one still above capacity, without bank clobbers, gets these beams in
  turn, while its excess stays above what its exit forces, under the
  retry's acceptance rule. The retries of a block then have an allowance
  of their own (`retry_max_evaluations`, 100,000 evaluations together) in
  place of what the ordinary searches left of theirs; a retry that
  exhausts it keeps its incumbent.

Every schedule of a block has at least the peaks of the block's exit, so no
retry, the default one included, runs for a block whose excess is that of
its exit already.

Wider beams for short blocks, 64 and 256 states after the retry's 16, were
tried and dropped: they lower the modelled excess of a few blocks at a
large share of the search's work, and no executed instruction count moved.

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
