# Block frequencies and function cost

The cost estimator compares the same function immediately before and after
register allocation. It measures the whole MIR, including original loads and
stores, copies, spills, reloads, rematerializations, and edge reconciliation.
It needs no instrumentation in the allocator and also notices instructions
that a pass removes or replaces.

```sh
uv run python cg_test.py --regalloc-cost test/inputs/euclid.ll
```

Assembly goes to stdout (or `-o`); the report goes to stderr. The report contains
static cost, estimated cost per function entry, and the signed difference.
Lower cost is better under the model. These are heuristic units, not cycles.
Normal code generation does not compute these statistics unless requested.

Use `--emit-cost` for a snapshot after block layout, including fallthrough
discounts and the lowered prologue/epilogue instructions:

```sh
uv run python cg_test.py --emit-cost test/inputs/euclid.ll
```

It also reports to stderr and can be combined with `--regalloc-cost`. The
prologue is charged once per function entry; each return or tail-call epilogue
is weighted by its block's frequency. Only emitted blocks contribute. Labels,
directives, and alignment padding have no cost. Non-fallthrough jumps count as
instructions. The report comes from an after-layout hook, so it also runs for
`--stop-after=scheduler.block_layout.layout_blocks`. Earlier stop points do not
produce it. `x86.cost.estimate_layout_cost()` returns the numeric `FunctionCost`
snapshot; `x86_emit_function()` only writes assembly. Prologue and epilogue
lowering runs before block layout, so the cost calculator prices the resulting
instructions directly.

## Instruction cost

`estimate_function_cost()` accepts a callback from an `Operation` to a finite,
nonnegative cost. The x86 implementation is `X86CostModel`:

```text
instruction cost = instruction + load * MAY_LOAD + store * MAY_STORE
```

All three parameters default to 1. Ordinary instructions therefore cost 1,
loads and stores cost 2, and instructions with both memory traits cost 3.
Before block layout, every unconditional jump has its normal instruction cost.
After `BLOCKS_LAYOUTED` is set, the model uses the stored block order to discount
fallthroughs and account for conditional branch elimination or expansion.
Returns and tail calls retain their ordinary instruction cost.
The memory penalties add: an instruction that reads and writes memory incurs
both. A register copy costs the same as another ordinary instruction. The
parameters can be changed in Python, or another callback can distinguish
particular instructions. No CPU timing data is assumed.

Classification uses the existing instruction traits, not opcode spellings or
the presence of an address operand. In particular, LEA is not a load. The
traits describe potential accesses rather than their size or number, and only
capture implicit memory effects where the instruction definition marks them.
Calls do not include execution costs of their callees. Non-machine and
unscheduled operations such as state and frame bookkeeping cost zero.

## Cost snapshots

For each block, the estimator records numeric snapshots:

```text
static block cost = sum(instruction cost)
weighted block cost = static block cost * frequency weight
function cost = sum(block cost)
```

The before/after measurements share one frequency snapshot made after critical
edge splitting. Register allocation currently leaves that CFG intact. Measuring
after allocation includes deferred spill stores at their actual placement. A
copy inserted in a predecessor is charged at that block's frequency, even if
the copy serves only one outgoing edge: it executes whenever that block does.

Unreachable blocks contribute to the static total but have zero weighted cost.
The estimator rejects a snapshot whose reachable CFG has changed. Instruction
and operand edits that preserve successor slots do not invalidate it.

The regalloc comparison uses MIR before frame layout and emission. It excludes
stack-frame adjustments and final fallthrough-branch elimination/expansion;
the post-layout snapshot includes these changes. Frame adjustments are ordinary
MIR instructions inserted by `x86.prologue_epilogue.x86_prologue_epilogue`.
`cg_test.py --emit-cost` reports the estimate from an after-layout hook, before
emission or a stop-after-layout request. Both exclude instruction
scheduling effects, cache behavior, instruction sizes,
and instruction-specific latency. It is useful for comparing allocations with
the same model and branch assumptions, rather than predicting run time.

## Branch probabilities

MIR passes take their probabilities from `mir_branch_probabilities()`
(`mir/branch_probability.py`): LLVM's static estimate, which the terminators
carry from the transfer of the LLVM IR, or its local part for branches
without one (doc/branch_probability.md). `compute_branch_probabilities()`
below is the generic structural model that the analysis tests use for
graphs of their own.

`compute_branch_probabilities(loop_info, successors)` takes the existing loop
tree from its caller and snapshots the reachable graph. Each ordinary edge
gets weight 1; an edge leaving the source's innermost loop gets weight 0.1.
Weights are normalized separately at each source. A continuation/exit pair
therefore gets probabilities 10/11 and 1/11. A single successor has probability
1, terminals have no distribution, and ordinary branches split equally.

The exit test considers loop ancestry, including entry into nested loops and
edges between sibling loops. Leaving several loops incurs the penalty once.
If every edge exits the source loop, their probabilities are equal. Distinct
successor slots are preserved, including parallel edges to the same node.
The exit weight is configurable and must remain positive, so the probability
graph has the same reachability and SCCs as the supplied loop tree.

## Frequency calculation

`compute_block_frequencies(loop_info, probabilities)` calculates expected block
visits per function entry. Entry frequency is 1, while a loop header can have a
frequency much greater than 1. For a finite result, each block satisfies:

```text
frequency[v] = (1 if v is entry else 0)
             + sum(frequency[u] * probability[u -> v])
```

An edge's frequency is its source frequency times its probability. Summing
edge frequencies accounts for parallel successor slots individually.

For single-entry loops, the analysis works through the loop tree inside out:

1. Replace child loops with summaries. A summary records local execution counts
   and eventual exit probabilities, which are different quantities.
2. Inject mass 1 at the header. Suppress edges returning to that header and
   propagate mass through the remaining acyclic layer.
3. Sum the mass reaching exits. The expected number of header visits is the
   reciprocal of that sum, equivalently `1 / (1 - backedge_mass)`. Summing exits
   directly avoids cancellation when almost all mass returns to the header.
4. Scale local visits and exit masses. An inner loop may execute many times
   but still transfer control through an exit only once per entry.

The root's collapsed graph is acyclic. Propagate entry flow through it, then
expand each loop summary outside in. A child's local counts are multiplied by
the number of entries into that child, so nested loops naturally multiply
frequencies. Under the generic model a Euclid-shaped loop has estimated
condition frequency 11, body frequency 10, and return frequency 1; under
LLVM's estimate, which MIR uses, a loop with one exiting branch runs 32
times per entry.

The existing loop tree represents cyclic SCCs, including irreducible regions.
Its selected header need not dominate its members. The analysis checks actual
entry edges; when a top-level SCC or one of its descendants has non-header
entries, that entire top-level SCC uses a local solve of `(I - P.T) f = input`.
Dense Gaussian elimination with partial pivoting preserves the actual incoming
distribution among entry nodes. It is restricted to these irreducible regions;
the ordinary path uses DAG propagation. Loop-scope construction/inspection costs
up to `O(depth * (V + E))`; the solve on `n` nodes uses `O(n^3)` time and
`O(n^2)` space.

A top-level SCC of more than `EXACT_IRREDUCIBLE_LIMIT` (2,000) blocks is
approximated instead, as LLVM's BlockFrequencyInfo does since upstream
7a129526e98e (`solveIrreducibleMass()`). An interpreter's computed-goto
dispatch is such a region, CPython's `_PyEval_EvalFrameDefault` for one, and
a profile that inlines into it makes it several times larger, beyond what
the cubic solve can do in a compile. The approximation summarizes loops inside out
as for reducible ones. A loop entered at a block other than its header is
flattened, with every such loop inside it, into one irreducible SCC whose
members are its blocks and the single-entry loops in it, which stay
packaged with their summaries: LLVM's natural loops and irreducible cycle.
The chain among those members is iterated from a uniform split towards its
dominant eigenvector, at most 16 times (a periodic chain never settles,
and LLVM found more iterations no more accurate). A member's visits
per entry are its share of that vector divided by the share that leaves the
SCC, which is LLVM's loop scale, and the exits are distributed by their
shares. Flow is then conserved at every block outside such SCCs, and the
whole entering flow leaves each SCC, but inside one the frequencies are an
approximation that ignores how the entering flow divides among its entries.
It costs `O(16 * E)` per SCC. Below the limit nothing changed, so smaller
functions keep their exact frequencies.

A profile's `!irr_loop` header weights, the counts of entries into the
headers of an irreducible loop, reach MIR as each block's `irr_loop_weight`
(`BranchProbabilityInfo.header_weights`). As in LLVM, the approximation
holds the members that carry one at their counts and lets the others settle
around them over the same iterations; counts that are all zero fix nothing,
and the uniform start stays. The exact solve does not read them: its system
already determines every frequency from the branch probabilities.

Closed reachable SCCs have infinite expected visits under the branch model.
They send no flow onward and do not invent an exit. Frequency queries retain
infinity, while `bounded_weight()` gives heuristic consumers finite weights.
Function costs cap weights at 1,000,000 by default (configurable), and reports
explicitly indicate when the cap was applied. Large finite frequencies are
clamped to the cap as well: register allocation, frame and cost decisions
take `bounded_weight()`, and their constants are tuned to clamped weights.
Decisions that only compare weights with each other, block layout and
edge-move hoisting, take `scaled_weight()` instead, which, where the
largest finite frequency exceeds the cap, scales all finite frequencies
down by the same factor: a profile's counts make a hot loop of `main` run a
billion times per entry, and clamped, its blocks and edges would all weigh
the same, its loops could not be rotated, and every edge would pass a
share test. `scaled_edge_weight()` is an edge's share of its source's
scaled weight. This permits meaningful finite
before/after differences for nonterminating functions. Unbounded frequency
results continue to describe the original model.

Floating-point rounding is expected; tests check conservation with tolerance.
Extremely small probabilities can underflow and ill-conditioned irreducible
systems can lose precision. The implementation raises on a numerically vanished
escape probability or a singular transient system rather than assuming an exit.

## Register pressure

`cg_test.py --register-pressure` reports maximum GPR and XMM demand per block
and for the function after scheduling, before allocation. It includes clobbers,
dead outputs and fixed-register requirements. The generic Python API is
`analysis.register_pressure.compute_register_pressure`; the x86 adapter is
`x86.register_pressure.x86_register_pressure`. See
[the counting model and examples](../doc/register_pressure.md).

`--scheduler=pressure` enables experimental block ordering using that pressure
model. `scripts/schedule_compare.py FILE.ll...` compares it with the current
scheduler and writes CSV, including post-allocation costs. It recomputes block
frequencies after each allocation so allocator-created edge blocks are included.
Costs are heuristic units and require runtime validation. The research and design are in
[doc/scheduling_research.md](../doc/scheduling_research.md) and
[doc/scheduling_plan.md](../doc/scheduling_plan.md).

## Register copies after allocation

`python -m analysis.copy_inventory FILE.ll...` lists, per function, the
weight of the register copies in the allocated code by the reason each one
is there: whether its source could have had the destination's register from
its definition on (`avoidable`), or what speaks against that. `--readers`
splits each reason by what reads the copy: an operand or block argument in
a fixed register, an operand its instruction overwrites, a block argument.
`--groups` adds whether the values that share a register with the source
and those that share one with the copy could all have had one
(`analysis/copy_groups.py`): `joinable` where a register is free for both
groups with all else left in place, or what keeps them apart.
Weights are static block frequencies per function entry, so compare shares
within a function, not sums over functions. The module docstrings define
the reasons and the outcomes.

## Static state-DAG comparisons

`scripts/state_compare.py --strict INPUT.ll...` emits one CSV row per function,
state mode and scheduler, reparsing input for every configuration. Each run
uses the verified canonical pipeline through assembly emission. Failed runs
have an explicit status/error and empty metrics; matched comparisons must omit
both sides when either fails. This tool measures no execution or compile time.

The columns describe distinct stages:

- `groups`, `group_loads`, `largest_group`: potential parallel groups on prepared
  LLVM IR in either mode, excluding dynamic-alloca blocks. Groups have at least
  two loads; their counts include instructions whose value results are unused.
- `selected_joins`: actual MIR joins after selection. Contraction and state
  forwarding mean these are not a one-to-one count of source read groups.
- `selected_read_forms`: non-MOV, non-call read-only memory opcodes;
  `selected_rmw_forms`: non-call read/write opcodes; `selected_memory_calls`:
  memory-indirect calls/invokes. These count selected forms, not all folded LLVM
  loads: legalization and flag sharing can also change the counts.
- `gpr`, `xmm`: function pressure maxima before allocation. `block_*_sum` sums
  the block maxima to expose changes hidden by a call's function-level peak;
  these sums are unweighted and are not whole-program register demand.
- `static`, `weighted`, `capped_blocks`: post-allocation heuristic cost, using
  freshly computed frequencies on each allocator's resulting CFG.
  `allocated_ops` excludes dependency-only and unscheduled pseudos, but counts
  branches before layout eliminates fallthroughs.
- `new_copy_ops`: newly created MOV64rr/MOVAPSrr/VMOVAPSrr operations surviving
  allocation, relative to operation identities before allocation. It does not
  count preexisting moves retargeted by allocation or copies later eliminated.
- `spill_slots`: frame objects first seen after allocation. `spill_reads` and
  `spill_writes` count operations referencing those objects; `spill_weighted`
  charges those operations with the same frequency-weighted heuristic model.
  Callee-save spills are included. Original locals and ABI argument slots are
  excluded; this is a surviving-slot/access measurement, not allocator events.
- `asm_instructions`: emitted assembly instruction lines, including frame
  adjustments and final branches, excluding directives/labels/alignment padding.

Static metrics are independent of CPU contention, but they do not measure
instruction latency, cache behavior, code size in bytes, or program speed.
Record the compiler revision, working-tree hashes and input hashes with a run;
record numeric results in `doc/benchmark_log.md`.

MIR debug dumps use `%name` for SSA values, `$RDI` for physical registers, and
`$x.equal` for named conditions. See [MIR text conventions](../doc/mir_tests.md)
for numbering, symbol quoting, and register annotations.

## Benchmark artifacts and concurrent runs

`scripts/bench.py --state DIR` shares immutable cache entries under `DIR/data/`.
Every invocation retains a unique `DIR/work/run-*/` workspace. `--work-name NAME`
changes the group to `DIR/NAME/run-*/`; concurrent invocations of the same group
still get separate directories. The harness prints the path and records it as
`work_directory` in its JSON report. Each workspace holds the executable,
assembly and profile links, plus private copies of benchmark runtime data.
Delete old run directories manually when their artifacts are no longer needed;
this leaves the reusable `data/` cache intact.

`ll_files` is an atomic convenience link to the most recently requested input
set. Compilation uses the immutable cache paths, so replacing that link does
not change another run's inputs. Entry locks protect cache publication and
shared CMake configuration/input generation. Inputs are copied under the suite
lock before any program runs, and their initial snapshot identifies the runtime
cache even if a program later creates output files.

Only fresh perf measurements take `DIR/perf.lock`. It covers all CPUs in that
state because separate cores still share caches and power budgets. Cached perf
results, compilation, checks, `--no-run`, and Callgrind with `-e ''` do not take
that timing lock. Heavy compilation or profiling can still disturb timing;
coordinate quiet measurements separately across different state directories.
Explicit shared instruction-database writes have their own database lock.

Assembly reuse for `llpc` follows compiler content, including generated x86
register/instruction/feature tables, transitive analysis and LLVM printer code,
and the selected Python interpreter. Documentation, tests, harness scripts and
checkout paths do not identify assembly; two clean checkouts with the same
compiler contents share entries. A tracked code/data or generated-table change
invalidates assembly. Checkouts must still be clean before and after a compile.
Perf and Callgrind follow executable contents and runtime inputs, so a compiler
change that produces an identical executable can reuse those measurements too.

The linker receives explicitly assembled, consistently named objects under
`PROGRAM.objects/`. Linking assembly directly through clang can put a random
temporary object name into ELF file symbols when `.file` is absent; that changes
the executable hash even though its instructions are identical. Stable object
names preserve complete executable identity, including symbol tables, across
private workspaces and documentation-only commits.

## Benchmark profiles

See [the harness guide](../doc/bench.md) for state directories and complete
fork/exec/thread profiles. A process run has a `.callgrind` JSON manifest;
use its raw profile files with `callgrind_annotate`. The `.callgrind.asm`
file and instruction database aggregate the benchmark executable across
its processes, excluding inherited pre-fork counters.

# Call preservation decisions

`analysis/call_preservation.py` explains why the allocator keeps or does not
keep a value in a callee-saved register across a call. It wraps
`_try_preserve()` of `regalloc/regalloc.py`, reports the free-register and
cost tests it sees, and delegates unchanged, so the code is the same as
without it. It takes the `cg_test.py` arguments:

```sh
.venv/bin/python -m analysis.call_preservation --function NAME FILE.ll -o OUT.s
```
