# Scheduling research

The original proposal below dates from September 2026. The
[pressure scheduler](pressure_scheduler.md) now implements the bottom-up
search on x86. See [scheduling](scheduling.md) for the current pipeline
and [register pressure](register_pressure.md) for the measurement model.
The later [loop investigations](#floating-point-loop-investigations)
examine where the model predicts actual spills.

## Recommendation

Build a scheduler around the actual live-value frontier and a dependency DAG.
Start with deterministic bottom-up list scheduling, compare it with a top-down
variant, and add bounded search for difficult blocks. Measure both peak pressure
and the duration of pressure, separately for GPR and XMM. Treat fixed registers,
tied operands, clobbers, and EFLAGS as first-class constraints.

This is a proposal for this backend, not a conclusion that one published
algorithm will win here. Allocation cost and runtime must decide. In particular,
a lower pressure number is evidence about the schedule, not proof of faster
code. Use an exact small-block oracle to distinguish a poor heuristic from an
unavoidable limit imposed by the dependency graph.

## What the current implementation leaves open

The following observations come from this checkout, not the papers:

- `_register_need()` in `scheduler/schedule.py` collapses register demand into
  one scalar. It cannot distinguish a full XMM bank from available GPRs.
- Its recursively estimated expression cost does not maintain a live set.
  Shared values and values arriving from other blocks can therefore distort
  priorities. `_register_need()` also caps the contribution of multiple
  results at one and has no instruction-clobber footprint.
- `_add_loop_carried_order()` inserts ordering edges to improve reuse. These
  are useful preferences, but they restrict the search space beyond semantics.
- The state chain is already a dependence chain for memory and calls. A new
  scheduler cannot legally reorder independent loads past one another when
  that chain still orders them. Improving alias/state modeling is a separate
  project.
- EFLAGS is unspillable. The existing repair can move producers, recompute
  flags, and unfold memory comparisons while preserving their state position.
  A scheduler comparison must account for those added instructions.
- Generated x86 data provides register/instruction definitions, feature sets,
  and tuning properties; the scheduler has no operand-latency, issue-width,
  execution-port or micro-op model. `X86CostModel` counts instruction and
  memory-operation costs; it is not a timing model.
- Callee-save incoming values are ordinary live SSA values. The baseline
  pressure can consequently include values allocation will save once outside
  a hot loop. Optimizing the scheduler's surrogate and optimizing final spill
  placement are different problems.

## Findings from the literature

### Expression trees: retain the insight, change the abstraction

Appel and Supowit generalize Sethi–Ullman to trees with variable operand counts
and values occupying multiple registers. Their distinction between temporary
need while evaluating a subtree and the registers retained afterwards matters:
ordering by just subtree peak is insufficient when result sizes differ. The
proof relies on tree structure and side-effect restrictions. It does not make
a depth-first traversal optimal for a shared SSA DAG.
[Appel and Supowit, 1987, author manuscript](https://www.cs.princeton.edu/~appel/papers/sun.pdf).

For this compiler, a generalized tree estimate is a useful tie-breaker or seed
schedule. It should not substitute for measuring the live frontier. Splitting
GPR/XMM alone would improve the estimate's vocabulary without addressing its
missing DAG information.

### DAG minimum-register scheduling: use an oracle

Kessler's work gives an exact dynamic-programming approach to expression DAG
ordering. The useful principle is that different scheduling histories can reach
the same remaining problem, allowing state merging instead of enumerating all
permutations. Optimality is with respect to the problem modeled, not an entire
compiler pipeline. The publisher abstract was available; the survey below was
used to cross-check the algorithm discussion.
[Kessler, 1998](https://doi.org/10.1016/S0096-0551(98)00002-2).

Castañeda Lozano and Schulte's survey distinguishes ordering, machine-resource
scheduling, and integrated allocation. Its appendix on local pressure-aware
scheduling explains state merging and how adding timing objectives changes
search complexity. For our proposed oracle, a scheduled-node set determines
boundary SSA liveness, but a single scalar winner per set is insufficient when
we retain several bank peaks and additive costs: keep nondominated histories.
[Castañeda Lozano and Schulte, survey, Appendix A](https://arxiv.org/pdf/1409.7628).

### Register reuse as a scheduling objective

Govindarajan and colleagues construct instruction lineages whose intermediate
values can reuse a register, and fuse lineages to reduce register need. They
also use an integer-programming formulation to evaluate heuristic quality.
This is especially relevant to an out-of-order CPU backend where spill code
can dominate differences in static instruction overlap. Its abstract model
still needs adaptation for two banks, implicit fixed registers and clobbers.
[Govindarajan et al., 2003, author manuscript](https://webdocs.cs.ualberta.ca/~amaral/papers/LRA-TC-2003.pdf).

Here, reuse should be rewarded through actual last-use information and operand
ties. Do not turn every desirable reuse into a permanent dependency: competing
reuse opportunities can constrain one another. The existing loop-carried rule
is a concrete place to compare hard edges with soft preferences.

### Register saturation is a different quantity

Touati's register saturation is the maximum register need over *all* legal
schedules of a DAG. Reducing it can constrain the DAG so later scheduling stays
within a limit. That is different from measuring the maximum pressure of the
one schedule currently in MIR. It provides an alternative way to separate
register restrictions from instruction scheduling, with its own optimization
cost and assumptions.
[Touati, 2005, author manuscript](https://www-sop.inria.fr/members/Sid.Touati/publis/ENTCS-2005.pdf).

For this project, compute pressure for candidate schedules first. Saturation
analysis is a later possibility for proving that an entire region is safe to
schedule for latency; it is not needed to build the initial scheduler.

### LLVM: a useful engineering reference

LLVM's generic machine scheduler maintains top and bottom boundaries, tracks
pressure, and uses hierarchical candidate decisions. The inspected
`GenericScheduler::tryCandidate()` considers physical-register bias, pressure
excess, critical pressure, and then additional latency/resource and ordering
heuristics. The hierarchy makes decisions inspectable. Its full implementation
also depends on machine models and infrastructure absent here.
[LLVM MachineScheduler.cpp](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/MachineScheduler.cpp),
[MachineScheduler.h](https://github.com/llvm/llvm-project/blob/main/llvm/include/llvm/CodeGen/MachineScheduler.h).

Our adaptation should share pressure logic between measurement and candidate
selection, explain why a candidate won, and cap scheduling effort. Two complete
one-direction schedules are a simpler first experiment than a converging
scheduler with two simultaneous frontiers. That choice is our engineering
judgment, not a claim that bidirectional scheduling is inferior.

A 2024 LLVM discussion describes cases where pressure-set prioritization and
cycle-oriented decisions performed poorly on an out-of-order target. It is a
useful failure report, not a controlled proof about all LLVM schedulers.
[LLVM PR 90181 discussion](https://lists.llvm.org/pipermail/llvm-commits/Week-of-Mon-20240520/1365561.html).

### Peak pressure is not the whole objective

Shobaki and colleagues distinguish peak excess register pressure from the sum
of live-interval lengths (SLIL). Peak excess captures the worst shortage;
interval-length cost responds to overlap throughout a region. Their ACO study
compares search approaches, inspects resulting spills, and emphasizes that a
function-wide allocator complicates the relation between local pressure and
spill code. ACO and branch-and-bound provide different search tradeoffs; neither
is a universal winner.
[Shobaki et al., 2022, full paper](https://athena.ecs.csus.edu/~gordonvs/papers/3505558.pdf).

The earlier SLIL paper is the source of the alternative objective; the
institutional record confirms its identity, while the accessible 2022 paper
above supplies the technical account used here.
[Shobaki et al., 2019, publication record](https://scholars.csus.edu/esploro/outputs/journalArticle/Exploring-an-Alternative-Cost-Function-for/99257847437501671).

For our implementation, record peak demand, integrated excess, and boundary
live-value area separately. Clobber reservations belong in demand/excess, but
are not live SSA intervals and must not be silently included in a metric
called SLIL. Keep the raw metrics even if selection uses a lexicographic key.

### Modern min-register heuristics: close shared live ranges

Chen's 2023 revision combines bottom-up Sethi–Ullman priorities with live-range
reduction, pressure-reducing choices, and clusters of consumers sharing sources.
A CP-SAT model supplies optimal answers for comparison. Clustering addresses a
real DAG failure mode: completing one branch at a time can leave shared sources
alive across several branches. The study is on GPU programs; its exact-search
corpus also excludes cases not solved within the time budget.
[Chen, 2023, revision 4](https://arxiv.org/html/2303.06855v4).

Borrow shared-source awareness as a soft preference. Our design initially uses
lookahead to close several related values without forcing all consumers into
one inseparable cluster. Large state-chain-connected groups must not become
one cluster merely because they share a state token. GPU occupancy thresholds
are not an x86 objective.

### Search-space reduction requires a matching proof

Shobaki et al.'s graph transformations add dependency edges to remove redundant
or inferior schedules while preserving optimality for the objectives they
analyze. This is useful for exact search, but preservation depends on those
assumptions. A transformation proven for interchangeable values is not
immediately valid for EAX/EDX, tied operands, or call clobbers.
[Shobaki et al., CC 2022, full paper](https://par.nsf.gov/servlets/purl/10379551).

Begin with only semantic edges and tested dominance pruning. Add reductions
one at a time and compare them against exhaustive schedules on small graphs.
Heuristic loop-copy preferences should not be described as optimality-preserving
transformations.

### Integrated allocation: valuable reference, larger scope

Unison jointly models register allocation and local instruction scheduling
through constraint programming, accounting for choices a pressure-only model
cannot predict. It demonstrates why improvements should ultimately be judged
after allocation. Adopting that entire representation and optimization model
would be a much larger change than replacing our per-block ordering algorithm.
[Castañeda Lozano et al., 2019, full paper](https://www.cs.tufts.edu/comp/150FP/archive/gabriel-hjort-blindell/combinatorial.pdf),
[Unison project](https://unison-code.github.io/).

Retain the existing allocators and use their generated code as the experimental
judge. An offline exact scheduler is a smaller first investment than a new
integrated allocator/scheduler.

### Timing models and newer directions

Operand-to-result latency matters on x86: treating every opcode as one scalar
latency loses information. uops.info provides measured latency, throughput and
port-use data, with methodology explaining this distinction. A future target
hook should therefore accept the producer result and consumer operand, not only
the opcode.
[Abel and Reineke, uops.info](https://uops.info/paper.html).

LLVM MCA uses target scheduling models to estimate throughput and resource
consumption. Its physical register-file statistics concern hardware renaming,
which is different from our architectural GPR/XMM pressure. Its accuracy depends
on model quality. Use it as a diagnostic alongside hardware measurements.
[LLVM MCA documentation](https://llvm.org/docs/CommandGuide/llvm-mca.html).

Recent searches also found parallel branch-and-bound work and adaptive scoring
on a RISC-V DSP. The former addresses search cost; the latter targets a different
machine and the accessible record is an abstract. Neither provides sufficient
evidence to choose it as this Python x86 backend's initial scheduler.
[Byrnes, 2024, thesis record](https://scholars.csus.edu/esploro/outputs/graduate/A-parallel-branch-and-bound-algorithm-for-register-pressure/99258162061801671),
[ISCAS 2025 paper record](https://epapers2.org/iscas2025/ESR/paper_details.php?paper_id=2538).

## Research questions to answer locally

1. How much headroom remains under the current state dependencies? Compare the
   current order with exact optima on small extracted blocks.
2. Does pressure area correlate with actual spilling better than the peak on
   our two allocators? Include call-heavy and callee-save-heavy functions.
3. Which direction wins on shared DAGs, loop counters, and mixed GPR/XMM code?
4. Does bounded lookahead close enough shared lifetimes to justify its cost?
5. How often does a pressure improvement lose to copies, flag repair, lost
   fusion, or later instruction combining?
6. Once a target timing model exists, what latency improvements are available
   without increasing excess pressure?

These questions define the implementation experiments. The literature narrows
the choices; it does not establish results for this checkout.

## Floating-point loop investigations

Separate extra work caused by an order from latency at the same instruction
count. A butterfly can keep an output temporary live while computing other
outputs, displacing an invariant factor and adding a spill or a reload on
every iteration. That is a scheduling/allocation interaction, even when the
arithmetic matches another compiler. In contrast, grouping independent loads
before several FMAs changes available overlap without necessarily changing
pressure or the emitted instruction count. Out-of-order execution can hide
that difference; instruction order alone does not establish a cycle loss.

Ooura's `cftmdl` illustrates the first case. Its scalar butterflies compute
differences for later output pairs before the earlier pairs have been stored.
Those values overlap with the twiddle factors and the remaining butterfly
inputs. The normal scheduler visits a store's value and state definitions by
register need; it does not give the preceding store a special completion
priority. The pressure scheduler prices bank demand, copies and live area,
which are estimates of allocation cost rather than the actual choice of
which invariant remains resident. Delaying a difference alone can keep both
of its inputs live longer; evaluate the complete output group rather than
assuming that a later computation always lowers pressure. Follow an apparent
improvement through allocation and inspect the executed scalar paths: large
vector paths can be present in the static function without running on the
selected workload.

For this butterfly, the existing pressure objective already recognizes a
spill-free order. The narrow beam discards the needed prefixes; a wider
beam finds an order that keeps the factors resident. Explicit
pre-allocation permutations that finish input pairs and output groups also
avoid the hot-loop spills. This is a search-breadth issue within the pressure
model. The [adaptive retry](pressure_scheduler.md#adaptive-pressure-retry) reuses that objective and graph.

SciMark's `LU_factor` needs a different diagnosis. The main packed update
body interleaves loads and FMAs, while llc groups the independent loads
before the FMAs. Its instruction-count gap also includes row-pointer,
bounds and remainder setup outside that body. Whole-program SciMark cycles
cover several numerical kernels, so they cannot assign a timing difference
to LU or prove that its load grouping is the cause. Its hot packed loop
already advances its index in place. SciMark's sparse multiply is a useful
control: its index-load/data-load/FMA order already matches llc despite
different FMA register ties. Use per-function and per-instruction counts to separate that setup from the update body before
considering a latency policy.

The isolated LU comparison confirms extra stack/setup work: hardware retired
loads and stores agree with the instruction-class deltas when stack RMWs
count as both a read and a write. Frontend and branch-recovery events do not
explain its loss. Inspect that glue before changing an already-overlapped
load/FMA body.

Manual assembly experiments can test an order before adding a scheduling
policy. Copy the assembly, preserve register dependencies and memory order,
and check that instruction sizes, function and branch addresses, and dynamic
counts remain matched. Use an isolated kernel harness when whole-program
timing would include unrelated work. Grouping LU's independent loads and
moving Ooura's first completed output stores earlier did not demonstrate a
consistent cycle improvement in the measured inputs. The latter experiment
retained every existing spill: it tests the order after allocation, not
whether an earlier scheduling decision could keep more factors resident.
That allocation-pressure question remains separate from equal-count latency.

Code position can instead affect instruction delivery. SciMark's sparse
multiply has a decoded-uop-cache/decoder-switch penalty in one position,
despite an instruction order matching llc. An alignment-only control removes
the slow mode without moving the other hot kernels. It moves the short loop
and its preceding guard, so it does not establish which boundary or cache
mapping is responsible. Keep this frontend/layout diagnosis separate from
instruction scheduling; see [block_layout.md](block_layout.md).

The [late loop pass](scheduling.md#loop-bodies-after-allocation) now uses
latencies after allocation. A pre-allocation experiment would also need a
target model for operand latency and execution resources, a bounded search
that accounts for loop-carried dependencies, and explicit pressure/copy
limits. Keep the current memory-state and unspillable-register dependencies,
and preserve accepted macro-fusion pairs and frame-pointer lifetimes.
Evaluate final allocated code at multiple code positions with repeated cycle
measurements; pressure estimates and instruction counts alone do not predict
latency. The dated evidence and the deferred leads are in
`doc/benchmark_log.md` and `TODO.md`.

### Choosing a loop order experiment

For a loop with a separate back-edge block, keep its instructions
before the reordered body when modeling an iteration. Check achieved
FP throughput against the port limit first. A full scheduler alone
also occurs at peak throughput. Similarly, removing rebuilds by using
ternary blends in place of VEX blends frees low registers but need
not shorten the critical path. Revisit only for dependent rebuilds.
For tied copies prefer testing a finished schedule. Pricing them early
in a partial schedule discarded solutions without excess pressure.
