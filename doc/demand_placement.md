# Demand-driven placement

Research and design, with the bounded convex-hull core now implemented in
`graph/demand_placement.py` and used by [code placement](placement.md).
`vzeroupper` placement on x86 uses it too. Spill placement and frame setup
are proposed clients; their existing passes remain unchanged. The implementation section below distinguishes what is
available from further possibilities discussed in this document.

This document concerns placement analysis and its compile-time budget. SSA
reconstruction is handled by the client and described separately in
[SSA construction](ssa_construction.md); it is not a blocker for the shared
placement helper.

**Demand-driven placement** is the descriptive name used here for a common
problem: place an operation at one or more legal sites so that its result or
effect is available on every path reaching a demand, while avoiding unnecessary
execution. This is not a claim that the name denotes one established algorithm.
Related literature calls particular instances code sinking, partial dead code
elimination, spill placement, and shrink wrapping.

## Three applications

| Application | Effect established | Demands | Static copies allowed? | Repeated execution on one path allowed? |
|---|---|---|---|---|
| Frame setup | An active frame | Operations and lifetimes requiring the frame | Yes, at alternative entry sites | No, under the proposed once-per-invocation policy |
| Pure computation | An available result | Uses of that result | Yes, for operations whose semantics permit it | Often legal, but undesirable |
| Spill store | A valid memory copy of a value | Displacements requiring preservation in memory | Yes, with proven source and slot availability | Sometimes legal for the same value in a private slot, but undesirable |

Static duplication and repeated dynamic execution are different decisions.
Copies in mutually exclusive branches can reduce the paths doing work without
making any execution do the work twice. Executing two copies on one path is
extra work even when it is legal. The initial design should avoid it in all
three applications; for frame setup this is also a correctness requirement.

Legal repetition does not imply that moving an operation is legal. A computation
may depend on memory, trap, produce a constrained register, or have other
observable effects. A spill can overwrite another value's slot or read a
register that no longer contains its source. Each application supplies its own
legality rules.

For computations and spills, the relevant unit is one dynamic value instance,
not necessarily a whole function invocation. Computing or storing a new value
on the next loop iteration is not redundant repetition of the previous value.

## Common model

The planner needs the following inputs:

- **Execution scope and initial state.** Where the operation becomes eligible,
  which operands/value instance it concerns, and whether its effect already
  exists on any incoming paths.
- **Demands.** Program points at which the effect must already be available.
- **Legal insertion sites.** Points where the operands, physical registers,
  memory state, and control-flow conditions allow execution.
- **Validity.** Which events invalidate the established effect, such as slot
  reuse or a new dynamic value instance.
- **Repetition policy.** Whether executing again is illegal or merely extra
  cost. The first implementation avoids repetition under either policy.
- **Costs.** Execution frequency, instruction cost, static size, added branches,
  and effects on value lifetimes.

Availability at a demand is a must property: every path reaching that demand
must establish the effect. At a merge, different incoming paths may establish
it at different sites. The planner establishes this collective coverage; the
client connects the resulting definitions to their uses. For spills, different
stores can establish the same slot contents. Frame setup similarly establishes
an equivalent frame state through several sites.

Use program points, not just blocks, when operand definitions and demands occur
in the same block. Edge uses occur after source terminator results; their
placement must respect that ordering. A block-level approximation must preserve
these distinctions when its plan is materialized.

The initial reusable case should have one common eligible entry, no existing
effect at entry, and no invalidation within the scope. General availability
with kills and partially established incoming state is a later extension.

## Objective

First preserve semantics and satisfy every demand. Within the relevant scope,
seek a placement that executes at most once on every path and avoids execution
on as many paths as possible. Among equally good placements, prefer fewer
static copies and branches, and shorter live ranges where beneficial.

This objective is stronger than minimizing an average execution count: it does
not pay for a saving on one path by repeating work on another. A future cost
model could consider such a tradeoff for operations where repetition is legal,
but the initial planner should not introduce it.

Avoiding repeated work does not by itself optimize register pressure. Sinking
a computation shortens its result's live range but can lengthen the live ranges
of its operands. Keeping one result across a loop can also cause spills.
Measure those interactions before treating the graph objective as a complete
machine-code cost model.

## A tractable core: the convex hull of demands

Assume a reachable DAG with unrestricted legal edge insertion, one eligible
entry, persistent effects, and no changes to the branching structure. Permit
edge splitting and copies of the placed operation, but no duplication of
ordinary blocks and no runtime tests of whether the effect already exists.

Let `M` be the demand nodes. Define reflexive reachability sets:

```text
F = nodes reachable from some demand
B = nodes from which some demand is reachable
H = F intersect B
```

Thus `H` includes the demands and every node on any path between demands. It is
their order-convex hull under reachability. Place the operation on every edge
entering `H` from outside. Give the scope entry a synthetic incoming edge so
entry demands are handled uniformly. Empty demands require no placement.

The region may have multiple entries, multiple exits, and disconnected pieces.
No single common dominator or postdominator is required for the insertion sites.
Two multi-source searches compute it in `O(V + E)` time and space.

### Coverage and no repetition

Every demand is in `H`, so every path to it crosses an insertion boundary unless
it starts inside `H`, in which case the synthetic entry supplies the operation.

A path cannot leave `H` and re-enter it: the intervening nodes would be
reachable from a demand and able to reach a demand, and would therefore already
belong to `H`. Consequently, each path executes at most one inserted copy.

### Which paths must execute the operation

For a node `v` in `H`, choose demands `a` and `b` with `a ->* v ->* b`. A prefix
through `a` already executed the operation. The shared continuation from `v` to
`b` cannot contain another execution. Every other prefix reaching `v` must
therefore also have executed the operation, or it would fail to cover `b`.
Reflexive reachability covers demands located at `v` itself; insertion there
is interpreted as happening before the demand.

Every path intersecting `H` must consequently execute the operation in any
valid placement obeying the assumptions. The construction executes it exactly
on those paths. It minimizes the set of paths paying for the operation, and
therefore their probability under any distribution over the modeled paths.
This statement needs no profile data.

This is a derivation for this restricted model, not a theorem attributed to the
papers below. It should be checked with an independent small-graph oracle before
implementation relies on it. It does not prove optimal code size, lifetimes,
or placement with unavailable operands or invalidations. All syntactic CFG
paths are treated as possible.

### A merge that forces otherwise unnecessary work

```mermaid
flowchart LR
    E[Entry] --> A[Demand A]
    E --> B[B]
    A --> J[J]
    B --> J
    J --> C[Demand C]
    J --> D[D]
    C --> X[Exit]
    D --> X
```

Here `H = {A, J, C}`. Insert on `Entry -> A` and `B -> J`. The path through
`B, J, D` executes the operation despite encountering no demand.

That execution is forced by the no-repetition requirement: a copy at `C` would
also execute after the copy needed for `A` on the path through `A, J, C`.
Without a copy at `C`, the path through `B, J, C` must establish availability
before reaching `J`.

If repetition were permitted, copies at `A` and `C` would avoid execution on
`B, J, D` while executing twice on `A, J, C`. This explains why legality of
repetition belongs in the interface even though the initial policy avoids it.

## Loops and availability scopes

For a function-wide invariant effect such as fixed frame setup, collapse
maximal strongly connected components into a DAG. Mark a component if any
member requires the effect. Boundary edges lie outside every cycle, including
irreducible loops. Retain the mapping to original edges for insertion.

This is conservative: an execution entering a marked component may avoid its
actual demand. The optimality argument applies to the contracted graph, not to
a more precise analysis of paths inside the component.

For ordinary computations and spills, operand availability limits contraction.
A value defined inside a loop cannot generally be computed or stored before
entering that loop. A loop-carried block argument denotes a new dynamic value
on each iteration. Do not apply function-wide SCC contraction to such values
and assume entry to the component is a legal insertion site.

Start with scopes where operands are already available before the contracted
loops. A later extension can reason about an iteration or another bounded
availability scope. Until that is defined and verified, retain the existing
placement for unsupported cases. The goal is to avoid repeated work in loops
where the particular computation is invariant, not to move every operation
outside every loop.

## Application-specific work

### Computation sinking

Current placement sinks one operation to the cheapest block between its
earliest legal position and the nearest common dominator of its uses.
Allowing several insertion sites removes that common-dominator restriction.

The demands are uses of all retained results. Duplication eligibility must
account for all results, effects, and constraints, not just rematerializability
of one result.

Continue visiting users before their producers: moving or duplicating a user
changes its operands' demand locations. This creates interactions among
placements, so an optimal placement for one fixed set of demands is not a
proof of globally optimal placement for all operations. CSE must not immediately
undo intentional duplication by merging the copies back at a common dominator.

### Spill stores

For a fixed value in a private slot, a store establishes a memory copy that can
serve later displacements without another store. Only displacements that need
preservation demand a memory copy; a dead or independently rematerializable
value may need no store.

Candidate sites must have a known physical source register. Definition
dominance does not prove that the register still contains the value. At a merge, incoming
paths can hold the value in different registers, which may require separate
edge stores rather than one shared store.

The current allocator defers stores and uses positions known to retain the
physical value: its definition and recorded eviction points. General placement
needs additional availability information. Account for register-unit overlap,
calls, transfers, reloads, and source-register reuse.

Slot sharing adds another validity condition: a stored copy stops being valid
when another value overwrites the slot. Moving stores must preserve the slot
interference proof and ordering against reloads. Initially use dedicated slots
or explicitly proven intervals of validity.

### Frame setup and teardown

The proposed scope is the entire invocation, with setup at most once. Demand
classification must include actual frame lifetime, not only direct stack
operands. A pointer into the frame can remain live and be accessed after the
instruction that produced it.

Frame teardown needs a companion plan. With a sound lifetime demand set,
teardown on edges leaving `H` permits framed and unframed paths to join with
the same ABI state. Returning transfers require restored state; terminal traps
need no teardown merely to balance setup. Do not assume every path reaches the
distinguished function exit.

If teardown is restricted to returns, mixed frame states can join earlier.
That restriction requires a different materialization strategy or conservative
region expansion.

Actual target instruction legality belongs in target-specific integration
documentation. Keep the graph planner independent of instruction encodings.

## Relation to SESE regions and established work

A single-entry/single-exit region provides matched boundaries for an enclosing
save/restore pair. Canonical SESE regions form a program structure tree.
Its hierarchy allows comparing internal placements with a pair around a larger
region. The formal edge-based definition includes a cycle condition as well
as dominance and postdominance; matching boundaries alone does not mean the
region executes only once per invocation.

Lupo and Wilken use this hierarchy to optimize callee-save placement. Their
search includes comparing the frequency cost of existing internal save/restore
sets with enclosing boundary placements. It is useful for reducing repeated
save/restore execution, for example around loops. The hull construction here
does not require SESE structure: its entries and exits can be multiple, and its
no-repetition property follows from convexity.

Ordinary minimum cuts express interception of all paths to demands. That alone
does not express the prohibition on executing at two insertion sites on one
path. A cut-based formulation would need to encode the remaining constraints;
the simple hull is sufficient for the restricted case described above.

Research connections:

- [Knoop, Rüthing and Steffen, *Partial Dead Code Elimination*, PLDI 1994](https://web.eecs.umich.edu/~mahlke/courses/583f19/lectures/Nov20/Nov20_slot3_paper.pdf).
  Sinking exposes computations that are dead on some paths. The paper also
  addresses interactions between successive motion and elimination steps.
- [Knoop, Rüthing and Steffen, *Lazy Code Motion*, PLDI 1992](https://www.cs.cmu.edu/afs/cs/academic/class/15411-f19/www/papers/krs92.pdf).
  Related theory for avoiding redundant computations while limiting unnecessary
  motion and temporary lifetimes.
- [Lupo and Wilken, *Post Register Allocation Spill Code Optimization*, CGO 2006](https://digitalcommons.calpoly.edu/csse_fac/21/).
  Hierarchical placement of callee-saved register saves/restores using execution
  costs and SESE structure. This is not identical to placing stores at ordinary
  allocator eviction points.
- [Johnson, Pearson and Pingali, *The Program Structure Tree*, PLDI 1994](https://iss.oden.utexas.edu/Publications/Papers/PLDI1994.pdf).
  SESE structure and its construction for general control-flow graphs.
- [LLVM shrink-wrapping research RFC, 2017](https://lists.llvm.org/pipermail/llvm-dev/2017-August/116131.html).
  Explores multiple save/restore sites and SCC boundaries to avoid insertion
  inside loops. Useful precedent independent of LLVM's usual single-placement
  dominance-based implementation.

## Execution frequencies and placement cost

Measured profiles and predicted frequencies can guide profitability without
changing the coverage and no-repetition proofs. A cold or unobserved path still
needs a valid definition or effect; zero profile samples do not make a CFG edge
unreachable. Keep the structural analysis independent of the source of weights.

### What frequencies do not change

For the unrestricted hull problem, equal-cost copies execute at most once and
the hull already minimizes the set of executions paying for the operation.
It therefore minimizes expected executions under every realizable distribution
over paths. Accurate profiles cannot find a better placement for that same
objective and model. The full hull does not need a profile-guided search.

Frequencies become useful when legal sites are restricted, when comparing with
the baseline, when limiting static copies, or when accounting for additional
costs. For example, several conservative repairs of an illegal boundary can
cause different extra paths to execute the operation. Neither repair need be
best for every path; frequencies can rank the complete legal alternatives.
The unrestricted optimality claim does not extend to such repairs.

### Cost at insertion sites

Let `f(e)` be an edge's expected executions per function invocation, or profile
counts with a common normalization. For edge insertion sites `S`, use

```text
expected executions = sum(f(e) for e in S)
operation cost       = sum(f(e) * cost(e) for e in S)
```

If the operation executes at most once per invocation, the first sum is also
the probability of executing it. For a scope entered several times per
invocation, the sum is an expected count; dividing by the expected number of
scope entries gives the average fraction of entries that execute it, when that
denominator is nonzero. This interpretation requires the corresponding
at-most-once-per-scope property. Linearity of expectation means edge counts
suffice for this additive objective; path profiles are not required.

For a copy inserted unconditionally in a block, use that block's frequency.
For an edge-specific copy, the source block's frequency generally overcounts
its execution. Use measured edge counts or `f(source) * p(edge | source)` with
predicted branch probabilities. Block counts alone need not determine edge
counts at joins and branches; do not infer an edge count by simply taking a
ratio of predecessor and successor block frequencies.

Use original boundary edges when costing a contracted SCC. Internal block
frequencies can be large because of iteration and are not the frequency of
entering the component. Where several original edges are consolidated into one
legal insertion block, cost the actual execution of that block and avoid
counting both the block and the replaced edge sites.

For example, suppose an operation currently runs before a three-way branch,
and the two branches needing it have probabilities 0.1 each. Two exclusive
copies execute an expected 0.2 times per invocation instead of 1.0. There is
no repeated execution; the cost is an extra static copy. If both alternatives
instead run on exactly the same paths once, profiles cannot distinguish their
operation count, though branch overhead and site-specific costs still can.

Frame plans can include teardown cost as a separate sum over teardown sites.
Only boundaries actually needing teardown contribute. For spill stores, include
any additional instructions required to make a particular site legal. Keep
fixed instruction costs separate from frequency weights so clients can improve
the cost model without changing the structural algorithm.

### Additional objectives and uncertain estimates

The initial policy continues to avoid repeated execution even where legal.
Profiles are not permission to trade a second execution on one path for a saving
on another. Compare alternatives that satisfy the repetition policy first.

Within that set, two reasonable policies are:

- Prefer the least execution, subject to hard limits on copies and added edge
  blocks; break ties using static size and branch overhead.
- Use an explicit size/speed tradeoff, for example estimated dynamic cost plus
  a configured penalty for emitted bytes. The coefficient expresses compiler
  policy; bytes and estimated execution cost are not interchangeable units.

The first is a simpler starting point. A broader cost function can legitimately
keep the baseline or choose a larger framed/computed region even though the
abstract hull executes on fewer paths. Record which objective made that choice
instead of claiming the result is still optimal for avoiding execution.

Predicted frequencies and sampled profiles are estimates. Use a stable tie rule
and, where appropriate, a minimum predicted benefit before increasing code
size. Preserve conservative fallbacks for missing or inconsistent weights.
In particular, noisy edge weights can violate flow conservation and appear to
rank a superset of executed paths more cheaply than a subset. The proof of
pointwise improvement remains valid; contradictory weights do not refute it.
Correctness and reachability always come from the CFG and semantic facts.

### Frequencies also allocate the optimization budget

Estimate the baseline's dynamic cost and the potential saving before spending
much effort on a request. Prioritize expensive, frequently executed operations
with demands apparently confined to colder branches. Requests already executing
rarely, or with negligible operation cost, are less likely to justify a large
search. This is a heuristic ranking, not a proof of achievable improvement.

For a nonnegative additive runtime cost, the baseline's total cost is an upper
bound on the runtime saving from eliminating that operation's cost entirely.
If even that bound is below the policy's minimum benefit, skip the advanced
query. Counting copies and applying size limits still use actual plan facts.
Keep prioritization itself cheap and budgeted, and respect producer/consumer
ordering when requests are dependent.

Costing a completed set of `s` sites is `O(s)` with constant-time weight and cost
lookups. Reusing frequencies across requests therefore adds no new asymptotic
graph traversal. Build or obtain the frequency analysis once, with its own
known cost, and version its weights separately from purely structural caches.
Updating profile data need not invalidate SCCs or reachability, but it does
invalidate cached cost comparisons and priority rankings. A cost-based search
over multiple repairs or alternatives still consumes the shared work budget.

## Complexity and reuse across a CFG

The hull is linear for one request, but that does not make a pass linear.
Let `V, E` describe the original CFG, `n, m` its condensation DAG, `Q` the
number of placement requests, and `k_i` the demands in request `i`. A request
may concern one computation, one spilled value, or the function's frame.

Building the SCC condensation once costs `O(V + E)`. Independent traversals
for every request then cost

```text
O(V + E + sum_i(k_i + n_i + m_i))
```

where `n_i, m_i` count the nodes and edges actually inspected for that request.
In the worst case this is `O(V + E + sum_i k_i + Q * (n + m))`. When there is
roughly one candidate per block in a sparse CFG, that last term is quadratic.
One frame request is inexpensive by comparison. Instruction-heavy blocks can
also make `Q` much larger than the block count.

### A shared structural index

Code placement and register allocation can reuse purely CFG-based information
for as long as they preserve the graph's entry, nodes, and edges. Moving or
adding ordinary instructions does not itself invalidate that information.
Use a structural index shared by requests and, where useful, by passes:

- Dense block and edge numbering, predecessor/successor arrays, and reachability
  from entry.
- Maximal SCC membership, the condensation DAG, topological order, and the
  mapping from condensed boundaries back to original edges.
- Available dominator information, subtree intervals for dominance tests, and
  facilities for common-dominator queries used by cheap fallback placement.
- Existing loop structure and frequency estimates when their own validity
  conditions still hold.
- Optional exact reachability data or bounded caches of structural queries.

Reuse existing analyses before building replacements. In particular,
`graph/loops.py` computes a nested loop decomposition with documented cost
`O(D * (V + E))` for nesting depth `D`. The helper needs only maximal SCCs for
the function-wide invariant case. Reuse that information if already available;
otherwise an ordinary SCC pass suffices, without computing all nested regions.
Do not describe the existing nested-loop routine as a linear SCC-only build.

Keep request-specific information outside this index: current uses, operand
availability, physical register contents, spill-slot validity, frame lifetimes,
and insertion legality. They can change while the CFG stays identical. A cache
of a complete placement needs stronger invalidation than a reachability cache.
Instruction positions and iterators are also not stable merely because block
edges are stable.

Splitting an edge or changing a branch invalidates structural data unless the
index explicitly supports that update. A first implementation should use
existing edge blocks where possible, or defer structural edits until a planned
batch is ready. Track a CFG revision; do not silently reuse an old index after
materialization changes the graph. Moving computations can still invalidate
other computations' demand plans within a structurally unchanged batch, so
compute those plans against the current uses or track their dependencies.

### Traversals, reachability bitsets, and batching

There are several implementation levels. A shared index does not require an
all-pairs reachability table.

| Strategy | Additional construction/work | Storage | Per-request hull work |
|---|---|---|---|
| Reused adjacency plus sparse traversals | Linear structural build | `O(n + m)` plus scratch | `O(k_i + n_i + m_i)` |
| Cached ancestor/descendant sets for selected nodes | Pay for each cached traversal, with eviction | Bounded by an explicit cache limit | Combine hits; traverse misses |
| Full ancestor and descendant bitsets | `O((n + m) * ceil(n / w))` word operations | `O(n * ceil(n / w))` words | `O((k_i + 1) * ceil(n / w))` word operations |
| Batch `q` requests as bits propagated through the DAG | `O(sum k_i + (n + m) * ceil(q / w))` word operations per batch | `O(n * ceil(q / w))` words | Hull memberships obtained together; plans still extracted individually |

Here `w` is the bitset word width. For full reachability, compute descendants
in reverse topological order and ancestors in forward order. A request forms
the union of the demands' descendant sets and ancestor sets, then intersects
the two unions. The batch variant instead propagates request IDs: forward
propagation says which requests have an earlier demand, backward propagation
which have a later demand. Intersecting the two at each node identifies the
requests whose hull contains it.

These costs concern hull membership only. Enumerating boundary edges, checking
legality, and constructing the actual plans remain necessary and can dominate.
A full scan of `m` edges for every extracted request would reintroduce `Q * m`
work even if membership calculation were cheap. Batch boundary comparisons can
use bitsets too, but each emitted request/edge association still costs work.

Full reachability is an option for small graphs with many queries, not a default
for arbitrary functions. Two dense `n`-by-`n` bit matrices need about 25 MB at
10,000 nodes and 2.5 GB at 100,000 nodes, before representation overhead. Python
integer bit operations process multiple words; count their size rather than
treating one language-level `|` as constant work. Account for allocation and
temporary bitsets in the memory limit as well.

Batching is most natural when many demands are already fixed, such as deferred
spill requests. Code sinking visits users before producers, so a producer's
demands can change after a user's placement. Batch only independent or otherwise
stable requests. Per-node reachability caches remain reusable despite these
changes because they contain no demand information.

All strategies must use the appropriate admissible graph. Full-function
reachability cannot replace reachability within an arbitrary restricted scope:
a connecting path may leave that scope or cross an invalidation. Reuse a common
index only where the scope rules justify it; cache separate structural views
only when their construction and storage fit the budget.

### Practical sparse queries

Start with traversals and measure their cost before introducing dense tables.
Use reusable scratch arrays with generation stamps or touched-node lists, so
clearing scratch does not scan all `n` nodes for every tiny request. Bound or
evict retained demand-set caches; computing and canonicalizing their keys is
work too.

Compute the backward set `B` first. The forward search from the demands may
then stay within `B`: every node on a path to a member of `H` can itself reach
a demand. This avoids exploring downstream tails with no later demand. The
backward search may still visit most of the graph; it has no unconditional
sublinear guarantee. Enumerate boundaries from the completed hull's adjacency
rather than scanning every edge when the hull is small.

Empty demands need no hull search. On a DAG, a single demand has a singleton
hull, so try a legal insertion immediately before it or on its incoming
boundary. If a loop component was contracted, this means before the component,
not inside it. Even this case must account for incoming edges and legality;
high degree is not constant work.

Reject unsupported operation kinds and scopes cheaply, before launching graph
queries. Use existing single-site placement as a candidate. Common-dominator
queries and dominance tests can reuse the structural index, but dominance does
not answer arbitrary reachability or prove physical-register availability.

## Bounded optimization with a valid fallback

There is substantial room to limit compile time because advanced placement is
optional. The helper should start from a known valid baseline, search without
changing the IR, and return either a complete replacement plan or a reason to
retain the baseline. A budget limits optimization effort, never correctness.

| Client | Baseline when advanced planning stops |
|---|---|
| Computation sinking | The existing legal single-site placement, or retain the current operation |
| Spill placement | The allocator's current placement at known-safe definition/eviction sites |
| Frame setup | Setup at entry and the existing return/tail-call teardown policy |

The client owns the baseline and its validity. It is not always constant-time
to produce: current placement already queries dominators and frequencies, and
the allocator already performs its ordinary analyses. Budget the additional
optimization separately. An unsupported scope may keep existing repeated work;
fallback is not a certificate that the stronger preferred objective was met.

### Budget every source of additional work

Use deterministic work counters for reproducibility, with both a request limit
and a shared function limit. A per-request limit alone still permits excessive
work across thousands of candidates. Include optional structural preprocessing
and all clients' uses of a shared index in the accounting, charging construction
once per actual CFG revision. Also cap memory and planned output growth.

Charge or bound at least:

- Visited nodes, inspected edges, demand enumeration, and bitset words processed.
- Instruction/use scans and client legality or availability queries. A single
  callback cannot hide an unbounded liveness analysis behind a unit charge.
- Boundary expansion from condensed edges back to original CFG edges.
- Cost evaluation and collection of proposed copies and boundary edges.
- Cache construction, graph rebuilds, and reconsideration of earlier candidates.

Bound plan size as well as search work. A small condensed boundary can expand
to many original edges, and many requests can collectively propose too many
copies. Cap copies per request and in total, counting the sites actually needed
after any proven consolidation into shared blocks. A high count can justify
keeping the baseline even when its execution frequency is higher.

Request budgets prevent one difficult value from consuming the entire function
budget. The function budget can be proportional to input size, with a separate
fixed cap for latency-sensitive use. Exhaustion skips remaining advanced
requests. Do not reset the budget after a failed attempt or each improvement
round. Request ordering should be deterministic; profitability estimates can
prioritize candidates without making their sorting cost invisible.

Exact limits should follow measurements. Record work consumed, peak scratch
memory, proposed output size, and fallback reasons so thresholds can be tuned
without guessing. An optional elapsed-time cancellation check can protect
interactive latency, but work counters give more reproducible output and do
not constitute a hard wall-clock guarantee in Python.

### Return only complete plans

The first helper can expose an outcome such as `Improved(plan)` or
`KeepBaseline(reason)`, where reasons distinguish budget exhaustion, unsupported
scope, illegal boundaries, and no profitable change. Its caller supplies the
baseline, shared CFG index, request facts, and budget; mutation is a separate
client operation.

Use this sequence:

1. Admit the request and any optional index construction against work and memory
   limits; apply cheap eligibility checks.
2. Compute the complete candidate hull and all its boundaries.
3. Establish insertion legality using the client's availability facts and
   bounded queries.
4. Check profitability and limits on the number of proposed sites.
5. Return the complete plan for the client to apply. Update or invalidate cached
   information when the client subsequently changes the relevant inputs.

Exhaustion in steps 1–4 discards the candidate. Never treat unvisited nodes as
unreachable or return only the first few boundary copies as an improvement.
Those shortcuts can miss a demand or execute twice. The helper does not mutate
the IR, so abandoning its search requires no rollback. The client's subsequent
IR construction is a separate concern.

This makes optimization incremental in quality: the baseline is always
available, and an improvement is accepted only when completely checked. Later
searches may retain the best complete plan while trying alternatives. A partly
explored hull is not itself a usable intermediate plan.

### End-to-end bound and initial recommendation

Let `N` count input instructions and operand/use records examined once to
discover requests, `W` be the shared budget for additional planning work, and
`K` the total size of returned plans. With a linear structural build, bounded
callbacks, and no hidden rescans, the additional analysis cost can be bounded by

```text
O(N + V + E + Q + W + K)
```

Optional dense indexes must be charged to `W` or to an explicitly bounded
shared preprocessing allowance. This expression excludes the compiler's
existing baseline work, IR construction, and required verification; it is not a
linear-time claim for register allocation as a whole. Charge repeated input
scans to `W`. Bound index, scratch, cache, and plan storage independently so a
time limit cannot first exhaust memory. With fixed budget factors and growth
caps proportional to the input, the additional analysis stays linear in input
size, at the cost of falling back more often on difficult functions.

Start with a reusable structural index, bounded sparse queries, and one exact
candidate per request, accepting it only after all its sites have been checked.
This is a small analysis rather than a general search engine. If measurements
show repeated graph traversals dominate, add bounded reachability caches or
small-graph bitsets. Stable batches of spill requests are another opportunity.
Keep general invalidations, iterative region repair, and unrestricted
recomputation outside the first helper; each complicates the proof and can
consume substantially more work without defeating the usefulness of fallback.

## Current implementation

`DemandPlacementIndex.build(loops, successors)` takes an existing `LoopInfo`,
contracts its maximal cyclic regions, and snapshots original and condensed
adjacency in `O(V + E)` additional time and space. This cost is paid once per
placement pass, separately from query fuel. The index contains no instruction
or demand information and is reusable while the CFG is unchanged. It is not
yet retained across compiler passes.

`DemandPlacementIndex.build(loops, successors, scope)` builds the same
index for one iteration of the loop `scope`: its nodes from the header,
without the back edges and the edges leaving it, its inner loops
contracted. A client checks that the scope has no other entry. This is the
first iteration scope; it serves `vzeroupper` placement (x86/vzeroupper.py,
doc/x86_vectors.md), whose demands are calls in a loop nested in one that
writes YMM registers.

`index.plan(demands, budget)` returns `DemandPlan(sites, covered)` or `None`.
`covered` expands the completed hull back to original nodes. Sparse backward
and forward traversals charge visited nodes and edges, including expansion
and boundary enumeration; no whole-graph scratch clearing is needed. A
`PlacementBudget` defaults to 100,000 shared units, 8,192 per query and eight
sites. Failed queries consume fuel too. These are initial conservative limits,
not measured tuning results. A caller can reuse a budget across requests.

For an acyclic hull node whose incoming edges all enter the hull, insertion
is in that node. Other incoming boundaries use their source node only if it
is acyclic and has exactly one successor. Entry demand uses the function
entry. If any boundary cannot be represented this way, the whole plan is
declined. Existing critical-edge blocks usually provide the needed sites.
No CFG changes, loop-local insertions or speculative boundary repairs occur.

Code placement computes its old single-site candidate first and then queries
the helper. It checks that the earliest definition dominates every site,
rejects unsupported result kinds and loop-local availability scopes, and
accepts only a strict frequency improvement. Block frequencies come from the
existing prediction analysis. The helper itself needs no frequencies; callers
could cost its sites with profile frequencies too. There is no new profile
input facility in this implementation.

Before mutation, code placement checks all original uses and the region's
predecessors, reserves materialization work, and prepares property copies.
Targets may decline unsupported properties. Materialization reserves its
estimated region/input/use/copy work separately, capped by `per_query` and
charged to the same shared budget. This bounds accepted output growth; it is
not an exact bound on SSA simplification or Python execution time. SSA details
remain in the separate [SSA construction](ssa_construction.md) document.

The additional graph analysis costs one linear structural build plus the
shared traversal budget. Candidate discovery and the original sink analysis
retain their existing costs. Client legality scans are bounded by the
completed query region and the operation's uses; there is no independent
hard memory cap beyond linear index storage and query/copy limits. This is a
smaller implementation than the full budgeting framework proposed above.

The public code-placement option is disabled by default: joins of copied
constants can hide rematerialization information from the allocator.
`demand_placement=True` and `cg_test.py --demand-placement` enable the experiment;
`--no-demand-placement` explicitly selects the baseline. Frame setup, spill
stores, iteration scopes for code placement, invalidations,
reachability caches, and enlargement to legal boundaries are future work.

## Validation and further work

Separate pure graph planning from mutation. A plan should describe the scope,
demands, insertion sites, and expected availability; clients supply legality
and apply the completed plan.
Frame teardown remains an application-specific companion operation.

Begin with the DAG case and no invalidations. Validate it by enumerating small
DAGs, demand subsets, and candidate insertion sets. Check every path for demand
coverage and at most one execution, and compare the set of paths doing work
against the oracle's legal solutions. Include synthetic entry and terminal
boundaries. Then add SCC contraction for effects invariant across those SCCs.

Essential examples include exclusive demands, sequential demands, bypasses,
mixed-history joins followed by another demand, unavailable operands, self
loops, nested and irreducible loops, several exits, and nonreturning paths.
Client legality tests should cover physical source contents, slot validity,
and required state ordering.

Test budget exhaustion independently of the graph oracle: a zero budget must
retain the baseline, and limits reached during traversal, boundary collection,
legality checks, or cost evaluation must leave the IR untouched. Verify shared
budget consumption across many requests and limits on proposed copies and plan
storage. Compare cached and uncached planning on
the same inputs, exercise reuse across instruction-only mutations, and ensure
CFG changes invalidate structural caches while changed uses invalidate demand
plans. Large sparse graphs and many tiny requests should expose accidental
whole-graph clearing or per-request preprocessing.

Treat illegal hull boundaries as an explicit limitation. Initially fall back
to the client's existing placement. Enlarging the region to find legal sites
requires reestablishing convexity and rechecking every boundary; arbitrary
repair does not inherit the unrestricted optimality proof.

Before adding allocator or frame clients, reconcile their source-availability
and state-ordering requirements with this model. The common graph planner
does not establish those client-specific facts.
