# Parallel loads and state joins

Status: steps 1 through 3 are implemented: the MIR join, downstream support,
state planning, lazy selection and compound load folding. Ordinary loads run on parallel state by
default; `cg_test.py --serial-state` preserves the serial comparison mode.
Compound folds contract the incoming dependencies and retain sibling loads.
The initial source inspection used `8343f4e`, 2026-09-27.
The selection interface is documented in [isel.md](isel.md). Target integration
and folding hazards are in [x86_state_dag.md](x86_state_dag.md).

## Implemented foundation

`mir/mistate.py` defines `STATE_JOIN` and
`join_states(block, states, *, fallback=None)`. The helper returns a state value,
flattens same-block joins, deduplicates inputs in encounter order and avoids
creating singleton joins. An empty input list needs an explicit state fallback.
It inserts a new operation before a terminator or appends to an unfinished block.
Inputs must dominate this position; build before scheduling or at a valid
scheduled insertion point. Flattening does not delete existing operations.

Raw MIR permits singleton and repeated inputs, but requires at least one state
input and exactly one state result. It prints, for example:

```text
%joined:state = g.state_join %left:state, %right:state
```

The `NO_CODE` trait distinguishes dependency-only operations from
`UNSCHEDULED`. Both schedulers retain all join dependencies; joins remain in
allocated MIR and emit nothing. Target cost, pressure-area sums, allocator
flow/next-use distances and false-dependency distances give them zero weight.
Peak pressure still observes registers live across the join; no register use
is added by a join. Search budgets still count DAG nodes, including joins.

The verifier checks state operand value types as well as constraints, join
arity, result type and ordinary SSA order. Tests use hand-written MIR through
placement, both schedulers, both allocators, frame lowering and emission, and
execute the load/join/store example. Selection constructs joins lazily from
the prepared LLVM input; tests also execute selected load groups through both
schedulers and allocators, with serial state as a comparison.

## Model

`StateJoin` is a variadic operation with state inputs and one state result.
A target-independent state-dependency plan describes the prepared LLVM
instructions before the selection worklists run. Selection materializes its
joins lazily.

Initially, only nonvolatile, non-atomic loads can share an incoming state.
Join their outgoing states before a store, call, another ordered effect, or
the end of the block. Pure computations between loads do not close the group.
Keep the existing single state block argument and single state operand on
each outgoing edge. There is no cross-block load motion in this change.

`StateJoin` names the operation's role in this IR. `Join` is also reasonable
but less specific; libfirm calls its corresponding node `Sync`, and LLVM
SelectionDAG uses `TokenFactor`. Avoid `StatePhi`: every join input is required,
whereas a phi/block argument receives a value from one incoming control edge.
The operation adds compiler dependencies; it does not emit a hardware fence
or require the processor to wait for all loads before issuing later work.

For example, the MIR dependency shape is:

```text
              s0
             /  \
       load p    load q
       a, s1     b, s2
             \  /
      sj = StateJoin(s1, s2)
               |
          store(sj, ...)
               |
              s3
```

The scheduler can interleave computations using `a` and `b`; the join concerns
their memory operations, not all users of their register results. If one load
computes the other's address, the ordinary data dependency still orders them.
Even potentially aliasing loads can share state: reads do not change one
another's memory contents. Phase one needs no alias analysis. Reordering around
a write would need additional proof and is deliberately outside this phase.

## Precedents checked in source

LLVM's `SelectionDAGBuilder::visitLoad()` uses the current root for ordinary
loads and accumulates their outgoing chains in `PendingLoads`.
`getMemoryRoot()` joins those chains through `updateRoot()`; volatile loads
flush ordering, and atomic loads follow separate lowering. This is a close
precedent for the proposed construction, though our selector processes values
backwards through worklists rather than building nodes in source order.
[LLVM SelectionDAGBuilder source](https://github.com/llvm/llvm-project/blob/main/llvm/lib/CodeGen/SelectionDAG/SelectionDAGBuilder.cpp).

libfirm was inspected in the clean local checkout
`/home/matze/dev/firm/libfirm`, commit
`114012d1d93427e63ba2f2ab51318e8a1b92f06c`:

- `scripts/ir_spec.py`, `Sync`: dynamic arity, memory mode. Its memory inputs
  must describe compatible contents; joining conflicting writes is not a
  substitute for ordering them.
- `ir/opt/parallelize_mem.c`, `parallelize_load()`: walks backwards within the
  originating block, bypasses nonvolatile loads, traverses existing Syncs,
  and bypasses nonvolatile stores only when alias analysis proves separation.
- `walker()` preserves dependencies for downstream users by joining the
  bypassed operations' memory outputs with the current operation's output,
  while replacing its input with the remaining necessary predecessors.
- `eliminate_sync_edges()` removes redundant dependencies. `ir/opt/iropt.c`
  also folds singleton joins, removes duplicates and flattens nested Syncs.
- `ir/be/ia32/ia32_transform.c`, `prevents_AM()` and `transform_AM_mem()`:
  folding a load requires dependency checks and removal of its own memory
  output from the joined input, to avoid a cycle. This affects our design too.

These are actual transformation and selection implementations, not just node
documentation. Public counterparts:
[node specification](https://github.com/libfirm/libfirm/blob/master/scripts/ir_spec.py),
[parallelization pass](https://github.com/libfirm/libfirm/blob/master/ir/opt/parallelize_mem.c),
[join simplification](https://github.com/libfirm/libfirm/blob/master/ir/opt/iropt.c),
[IA-32 selection](https://github.com/libfirm/libfirm/blob/master/ir/be/ia32/ia32_transform.c).
The local revision identifies the inspected snapshot; the links track upstream.

libfirm improves an already explicit memory graph. Our LLVM input has no state
edges, so constructing the desired graph directly is simpler than building a
linear MIR graph and then trying to recover memory semantics from opcodes.
We should borrow the join model and folding discipline, without initially
porting the broader alias-based parallelization pass.

## State plan

`isel/state.py` defines `StatePlan`, separate from both LLVM IR and MIR.
References identify a block's incoming state, an instruction's outgoing state,
or an immutable `StateJoinRef`. Join references use identity hashing and omit
graph links from their repr. The plan contains:

- `inputs[instruction]`: required predecessors for this instruction.
- `ends[block]`: all effects before the block's control transfer.
- `previous[instruction]`: textual ordered predecessor for pattern matching,
  kept separate from dependency information.

An instruction itself is the reference to its outgoing state; no separate
output table is necessary. `parallel_loads=False` or membership in
`serial_blocks` makes ordinary loads advance the base state directly.

The important distinction is between an individual load's output and the
state after a source-code prefix. Neither can stand in for the other once
loads are parallel.

Construction is a forward scan, with `base` and a list of `pending` loads:

```text
base = block_entry
pending = []

for instruction in block, excluding its terminator:
    if instruction is an ordinary load:
        input_state[instruction] = base
        pending.append(output_state[instruction])
    elif instruction requires ordering:
        input_state[instruction] = flush(base, pending)
        base = output_state[instruction]
        pending = []
    else:
        # Pure data computation: no change to memory dependencies.
        continue

before_terminator = flush(base, pending)
```

`flush(base, [])` returns `base`; one pending output returns that output;
several return a join. The base need not be an extra join input because every
pending load already depends on it. Use ordered deduplication. An empty join
must never invent an unconstrained state: the helper needs an explicit fallback
state. The planner produces joins with at least two distinct instruction
references. Selection forwards may later resolve those to the same MIR state;
raw joins permit duplicate inputs, and correctness does not require a separate
canonicalization pass.

A normal branch passes `before_terminator` on every outgoing edge. A stateful
terminator (such as invoke) consumes it and passes its own output according
to its lowering's edge semantics. A return, tail call, resume, or trap must
also retain the dependency even if there is no ordinary successor. Generated
switch blocks forward a single state; they do not reopen the source load group.

Build after LLVM normalization and target preparation have finished modifying
the instruction lists. Construction is linear in instructions plus reference
edges for this first phase. Do not construct a progressively larger join at
every pure instruction: only create one when the group closes.

## Boundaries and semantics

The parallel-load predicate must check both `ordering is None` and
`not volatile`; also exclude elementwise atomic vector loads and unsupported
address spaces. Atomic and volatile are separate properties in LLVM.
[LLVM atomic guide](https://llvm.org/docs/Atomics.html).

| Operation | First-phase treatment |
| --- | --- |
| Ordinary load | Read the shared base; append its output |
| Pure arithmetic, address calculation | Keep normal SSA dependencies |
| Any store | Flush, then consume/produce one state |
| Volatile or atomic load | Flush; keep serialized |
| Calls | Flush unless classified as independent or part of a read group |
| Integer division/remainder, `va_arg` | Preserve existing ordering |
| Fence, atomic RMW/cmpxchg, inline assembly | Boundary or explicit unsupported diagnostic |
| Stack/lifetime effects, constrained FP | Explicit classification; never assume pure |
| End of block | Flush; preserve one state per edge |

An ordinary read group may include a target-approved memory-free intrinsic
with no synchronization or unwind and a guaranteed return. The intrinsic
still consumes and produces state in its original block. Its result's data
dependencies remain intact. Sharing the read group's input avoids unnecessary
state dependencies from nearby loads through a chain of arithmetic calls.

The planner uses an explicit pure-operation allowlist and rejects an unknown
nonterminator. `llvm_instruction_needs_state()` includes unsupported fences
and atomic RMW/cmpxchg as ordered effects, so selection diagnoses them even
when their results are unused. A missing state-selection pattern raises
explicitly instead of silently dropping an effect.

Loads remain in their original block and between the same surrounding ordered
effects. A load that supplies another load's pointer remains ordered by data.
This does not require declaring all loads speculatable. Ordinary LLVM memory
accesses are the scope; do not generalize to recoverable faulting operations or
strict exception semantics without a separate model.

Pure intrinsics can initially remain conservative boundaries even if selection
eventually forwards their state. That forwarding must preserve the joined
input. Recognizing them as transparent in the planner can follow later.

## MIR operation and downstream integration

The implementation is in `mir/mistate.py`, next to the state type. It
defines a machine operation, so `mistate.py` imports `mioperation.py`, which
names `StateType` in annotations only and imports it under `TYPE_CHECKING`.
Use an `MIOperationName` with ordinary operand constraints, a single
`WriteState` result, and dynamically appended `type_state` operands through
`add_mi_operand()`. No fixed operand specs are needed for its inputs.

This avoids a plain `OperationName` with operands: `operand_constraints()`
returns an empty list for non-machine operations, while pressure measurement
currently zips operands and constraints strictly.

The join is scheduled after all its inputs and before its users. **Do not give
it `UNSCHEDULED`**: this repository stores such operations at the beginning of
the block, and the pressure scheduler excludes them from its dependency graph.
Keep joins through allocation and final MIR verification; emission explicitly
skips them. They have no registers, clobbers, execution latency, or code size.
There is no need for an unconditional `KEEP`: a join with no users is removable.

Required integration points:

- Verify state-only inputs, one state result, no registers/clobbers, and normal
  SSA dominance/order. Test malformed nodes as well as valid ones.
- Register the opcode with MIR parsing; printing already handles state types.
- Both schedulers must honor all its edges. Placement keeps it pinned through
  its state operands. Join canonicalization must not move it across blocks.
- Give it zero target cost and omit it from emitted-instruction distance
  metrics, including false-dependency distances.
- Peak pressure still observes the live set, but the pressure scheduler must
  give joins zero weight in live-area/excess-area/unspillable-area sums. An
  extra representational join must not simulate an instruction of execution.
- Keep register allocation's index-based distances consistent where possible;
  at minimum, document and measure any remaining pseudo-position effects.
- CSE may newly merge identical ordinary loads sharing a state. Check that
  barriers and volatile/atomic exclusions keep that transformation confined
  to accesses for which it is valid.

Flatten same-block joins and deduplicate inputs; fold singleton joins. Defer
expensive transitive reduction. Arbitrary arity need not mean unbounded search:
the scheduler already has budgets, and large-join handling can preserve every
dependency without inserting an artificial boundary between batches of loads.

## Delivery and validation

1. Implemented: the join operation and its parser/verifier/emitter/cost support, with
   hand-built MIR tests through both schedulers and both allocators.
2. Implemented: state planning and lazy resolution, including forwarding,
   exit edges and stateful terminators. Serial mode remains an experiment
   control. Closed CFG cycles are seeded even when no exit reaches them.
3. Implemented: `contract_load_state()` preserves external dependencies when
   folding the last ordered load into a call, invoke or read-modify-write
   operation. It checks retained state/data paths, handles nested joins and
   preserves the existing source-order restrictions. Outgoing call argument
   stores also consume the contracted state.
4. Static comparisons now cover serial/parallel state independently of scheduler
   and allocator choice through `scripts/state_compare.py`: read groups, memory
   forms, pressure, spill/copy costs and emitted instruction counts. Results
   and limitations are in [benchmark_log.md](benchmark_log.md). Execution
   tests cover both state modes; controlled runtime and compile-time
   measurements remain future work.

Structural tests must demonstrate shared inputs and a joined output for two or
more loads, including pure operations between them, aliasing pointers, and a
pointer-dependent load pair. Check every boundary, unused load values, block
arguments, diamonds, backedges, no-exit cycles, invokes and synthetic switches.
Ensure the last state reaches all edges and no state/data cycle is created by
folded instructions or state-forwarding intrinsics.

Execution tests should include aliasing load/store sequences and calls that
modify memory, plus folded comparisons, indirect calls with stack arguments,
read-modify-write operations, and dynamic stack allocations. Add randomized
small graphs to verify every schedule preserves data and required effect edges.

Measure group sizes, ready-set width, folds retained/lost, compile time, peak
GPR/XMM demand, post-allocation spill/copy cost, and generated-code runtime.
Removing false dependencies permits better schedules; it does not force the
scheduler to issue every load early or guarantee reduced register pressure.
Record measurements in `benchmark_log.md`, not in this design document.

Later extensions can use alias analysis to bypass disjoint stores, recognize
readonly calls, or track separate memory regions. They should refine the
planner's dependency relations while retaining the same join operation and
one-state CFG interface.
