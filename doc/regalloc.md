# Register allocation

The allocator walks scheduled SSA blocks in reverse postorder. It chooses
where values live at block entry, assigns registers instruction by
instruction, then reconciles the choices on each edge. It can decide to
spill a value long before it decides where to put the store.

Start with `allocate_registers()` in `regalloc/regalloc.py`. The walk is
shared by x86 and AArch64. Each target supplies register classes, reserved
units and hooks for copies, spills, reloads and rebuilding values.
[Scheduling](scheduling.md) has already repaired unspillable flag lifetimes
and the CFG has already had its critical edges split.

| Question | Where to look |
|---|---|
| Why is this value still live? | [Liveness and lookahead](regalloc_flow.md) · `liveness.py`, `flow.py` |
| Why did a join or loop header choose this register? | [Entry locations](regalloc_entries.md) · `entry.py`, `loop_invariants.py` |
| Why did this instruction need a copy? | [Instruction constraints](regalloc_operations.md) · `operation.py`, `calls.py` |
| Why evict this value or rebuild a constant? | [Eviction costs](regalloc_costs.md) · `costs.py`, `state.py` |
| Why did a store, reload or edge move appear here? | [Slots and transfers](regalloc_spills.md) · `reconcile.py`, `deferred_spills.py`, `post.py` |

Paths in the table are relative to `regalloc/`. The shared records live
in `context.py`.

## Original identities and current representatives

Allocation keeps two identities separate. The original pre-allocation value
keys immutable liveness, lookahead, and spill-slot bookkeeping. Its current
representative names the SSA definition holding its bits in the chosen
register. Copies, reloads, and synthetic boundary arguments map back to that
original value. Original IR block arguments remain independent identities;
reconciliation translates each incoming source to its destination argument.

A register and a valid stack copy are independent facts. After a reload,
both may hold the value. Evicting it again can then cost no store. A
slot number alone says nothing about whether the slot has been filled.
For a value that can be rebuilt, a *recipe* describes how to produce
it again, for example by materializing an immediate.

## One value through a join

Suppose a value `v` defined before a branch is read after the paths
rejoin. On the left it stays in register R1. On the right a call needs
R1, so the allocator spills `v` into slot S. Suppose the join chooses R1.

| Point | Register holding `v` | Valid copy in S | Work |
|---|---|---|---|
| Left exit | R1 | No | None |
| Right exit | None | Yes | The spill store must reach this path |
| Right edge into the join | R1 | Yes | Reload S into R1 |
| Join entry | R1 | No guarantee | Read the entry representative |

The two incoming definitions agree on a register. Only one path filled
S, so a later eviction cannot assume the slot already contains `v`.
The join can use a synthetic block argument to name the definition
that arrived. The allocator removes trivial arguments after connecting
the edges.

## Order of decisions

1. **Prepare the function.** Split selected invariants at loop headers,
   refresh liveness where needed and snapshot the original uses. Compute
   loop costs, estimate reloads around calls and identify compatible
   [phi spill slots](regalloc_spills.md#shared-phi-spill-slots).
2. **Choose the entry state.** Use the exit states of allocated
   predecessors. At a loop header a back edge can still be unknown.
   Use the loop body's needs to choose homes now and fill in the
   back edge later.
3. **Walk each instruction.** Resolve fixed-input conflicts, read
   operands, account for clobbers, then place definitions. The order
   matters when an instruction reads and overwrites the same register.
   Advance the lookahead cursor and record any demands for a spill.
4. **Record the exit state.** Save the locations of live values.
   Once all blocks have been visited, drop unused loop register
   obligations and reconcile the edges.
5. **Finish the transfers.** Place spill stores where they reach all
   required uses, connect boundary arguments and remove redundant
   stores. Targets can fold reloads and constants into their readers.
   Frame layout then assigns physical offsets.

## Choosing locations

A register must satisfy the operand's class and leave every other live
value available. Preferences break ties among legal choices. A *home*
is the preferred location at a particular boundary. Later pressure may
move the value again.

There is no fixed-register copy prepass. Ordinary preservation happens at the
instruction requiring it, even when the preserved value remains live in
successor blocks. A rare clobber can therefore use a free surviving register
without moving an earlier fast-path read. A loop entry deliberately chooses
fresh locations around its PHIs and body uses instead of inheriting the
preheader's choices. Reconciliation supplies those locations on entry and
backedges. Subsequent pressure can still evict a selected value.

At an [ordinary join](regalloc_entries.md#ordinary-joins), incoming
frequencies help choose among the locations that predecessors already
use. For a [loop entry](regalloc_entries.md#choosing-loop-entry-values),
the allocator also considers the cost of carrying each value around
the loop. Within a block it can [preserve a displaced value](regalloc_operations.md#preserving-a-displaced-value)
in a free register or [choose a victim](regalloc_costs.md#ranking-victims).

## Edge reconciliation

Each predecessor must deliver the destination's entry state. Copies,
reloads and stores on one edge form a parallel transfer. A swap, for
example, must preserve the first value before overwriting its register.

Edge code runs **before the source terminator**. If the source branches,
the code runs on every outgoing path. It must preserve the terminator's
inputs and every value another successor still needs. When an error
mentions a reserved register or a store that needs its own block, check
the split edges and the chosen homes. Allocation adds no blocks.
See [the two conflicts and how placement avoids them](regalloc_spills.md#edge-reconciliation).

## Debugging a decision

- To compare emitted code, distinguish spills from other
  [stack accesses](llvm_comparison.md#counting-stack-accesses) and count
  how often each path runs.
- To inspect the inputs to a decision, print [allocator analyses](regalloc_flow.md#printing-the-analyses)
  or [CFG frequencies and dominance](regalloc_flow.md#printing-the-cfg-analyses).
  The [pressure report](register_pressure.md) describes demand before
  allocation.
- To check that every read still gets the original value, use
  [`--check-regalloc`](regalloc_check.md). The [MIR verifier](mir_verify.md)
  checks register assignments and interference. A legal register holding
  the wrong value can pass that check.
- To exercise joins, calls and fixed operands, see the
  [allocation fuzzer](regalloc_fuzz.md). For the difference between a
  slot and its final address see [stack coloring](stack_coloring.md).

## Experiments

A heuristic under evaluation goes in behind a name in `REGALLOC_EXPERIMENTS`
(`regalloc/context.py`), off by default, and reads
`RegAllocContext.experiments`; `cg_test.py --regalloc-experiment NAME`,
which may be repeated, turns it on, and so does a `.mi` test's RUN line.
bench.py compares such variants from one checkout as configurations like
`-c base=llpc -c exp=llpc@--regalloc-experiment=NAME`, whose options are part
of the assembly key (doc/bench.md). An experiment becomes the default, or goes,
once its measurements say which; the heuristic a default replaced goes with
its experiment (doc/regalloc_ideas.md names the last commit that has those).

See the [experiment switches](regalloc_costs.md#experiment-switches) for
the individual controls, the [investigation index](regalloc_ideas.md)
for past decisions and the [original comparison](regalloc_plan.md)
for the alternatives considered. Measurements are in the
[benchmark log](benchmark_log.md).
