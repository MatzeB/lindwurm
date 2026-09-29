# x86 state DAG integration

Status: selection uses parallel ordinary-load groups by default. MIR parsing,
verification, scheduling, allocation, costing and emission support joins.
Compound folds with joined inputs preserve external dependencies through
`isel.state.contract_load_state()`. See
[state_dag.md](state_dag.md) for the generic model and source research.

## Selection entry point and lazy resolution

`x86_select_instructions()` runs generic preparation, wide-vector memory
lowering, dynamic-alloca normalization and constant-store merging before
building the state plan. Switch planning supplies a separate planned CFG;
selection uses its predecessor information for backward traversal. Components
not reached from exit roots are seeded separately, covering closed loops.

`_state_ref_value()` resolves a block-entry, instruction-output or join
reference. Instruction outputs return the existing `Forward(instruction)`;
`_set_or_enqueue_state()` puts those on the existing low-priority instruction
worklist. A join is created and cached on first demand, and its operands queue
their contributing states. This leaves the high-priority value worklist free
to fold loads into consumers before selecting them separately.

Incoming-block references use `_add_block_arguments()` and the effective entry
state, including ABI setup, and still enqueue predecessors. Temporary blocks
for replacement calls/expressions use the original instruction's state anchor;
they are not scanned as real control-flow blocks.

The APIs keep dependency and source-order questions separate:

- `_state_input()` returns the plan's input for an instruction anchor.
- `_state_pred()` returns its cached textual ordered predecessor for patterns.
- `_set_or_enqueue_block_end()` supplies the completed state to an edge.
- Stateful terminators supply their own post-effect state to their edges.

`_isel_builtin_state()` forwards through the same resolver, returning either
an existing `Forward` or an immediately materialized join value. Pure intrinsics
therefore preserve all incoming dependencies without extending `Forward` to
hold non-LLVM references. `_MemoryAccess` uses planned inputs for its external
anchor and keeps internal byval/varargs/libcall operations serial.

`parallel_loads=False`, exposed as `cg_test.py --serial-state`, retains serial
construction. Blocks with dynamic allocas are kept serial in either mode until
stack adjustments participate directly in the state plan.

## Folding: preserve the external dependencies

`_match_load_address_operand()` currently allows only a single-use load which
is its consumer's immediately preceding ordered instruction, in the same block
and not already selected. This conservative source-order gate remains. Volatile
and atomic loads are explicitly excluded. Wider folding needs dependency-cycle
checks.

For an ordinary arithmetic or comparison consumer, a fold represents the load
effect: it consumes `input_state[load]` and supplies `output_state[load]`.
The group's eventual join refers to that folded operation's state output.

A consumer which itself has an effect contracts its input dependencies using
`contract_load_state(plan, load, consumer)`. This recovers memory-form calls,
invokes and read-modify-write operations with sibling loads in their incoming
join, including virtual calls. Consider:

```text
load A: s0 -> sA
load B: s0 -> sB
store:  StateJoin(sA, sB) -> sStore
```

If B is folded into an in-place memory update, mapping `sB` to that update's
output while leaving its input unchanged creates a cycle. Replacing the
entire input with `s0` instead would drop the ordering after A, which might
alias the update's destination.

The compound operation must consume:

```text
StateJoin(sA, input_state[B]) -> compound B/store -> sStore
```

The helper flattens same-block joins, removes the consumed load output and
adds its input state. An iterative walk follows both retained state references
and LLVM data operands; if either folded effect is reachable, it declines the
fold. Phi results and other-block definitions are boundary values. The load's
input is also a boundary: it already precedes the load in the original DAG, so
walking earlier state history cannot reveal a newly introduced cycle. This
avoids repeatedly scanning earlier effect chains. The original plan remains
unchanged; selection materializes only the contracted input for this consumer
and maps both folded effects to the compound output.

The helper assumes a valid original DAG; it is not a replacement for general
MIR cycle verification. Unscheduled dependency-cycle detection is recorded in
`TODO.md`. Target patterns remain responsible for supported opcodes, single
data uses, addresses, volatile/atomic restrictions and prior selection.

With the existing textual-adjacency restriction, the foldable load is the
last ordered operation before its consumer. Earlier group members cannot
depend on this later LLVM definition, which makes this initial case tractable.
The helper checks that precondition explicitly. This step does not relax
source adjacency or permit crossing another ordered effect.

The same issue occurs for indirect calls. Their outbound argument stores
must start after the unconsumed sibling loads and before the call, without
depending on the folded callee-load output that the call itself will produce.
`_MemoryAccess.input_state` receives the contracted incoming reference for
outbound stores. Its LLVM anchor remains the original call; internal memory
operations remain serial. Calls with no stack arguments consume the same
contracted reference directly.

libfirm provides a useful implementation reference:
`ir/be/ia32/ia32_transform.c::transform_AM_mem()` removes the consumed load's
memory projection from a Sync and retains its other inputs, adding the load's
incoming memory. `prevents_AM()` checks other inputs for dependence on the
load. Its AMD64 call matcher is more conservative and explicitly leaves some
Sync cases unsupported; supporting a Sync node alone does not solve folding.
[IA-32 source](https://github.com/libfirm/libfirm/blob/master/ir/be/ia32/ia32_transform.c),
[AMD64 source](https://github.com/libfirm/libfirm/blob/master/ir/be/amd64/amd64_transform.c).

## Additional interactions found in this checkout

- Volatile and atomic loads close pending groups and remain serialized. The
  general folding matcher explicitly rejects both; tests check separate loads
  and their state dependencies.
- Dynamic allocas are selected early as fixed-RSP operations and later threaded
  with `thread_stack_pointer()`. They are absent from the current memory-state
  predicate. They need an explicit policy, not accidental treatment as pure.
  Initially keep blocks with dynamic stack adjustments on serial state
  construction, preserving the existing RSP model; enabling parallel groups
  there requires integrating stack effects with the plan and testing both
  RSP lifetimes and memory ordering.
- Constant-pool reads use unconstrained state and can be moved/rematerialized.
  Keep that separate from ordinary loads in the state plan; immutable-memory
  loads introduced by selection should not acquire unnecessary join edges.
- Wide-vector memory is already lowered before selection. The resulting
  ordinary load pieces can join a group; stores still close it. Preserve
  rejection of unsupported atomic vector accesses.
- `x86/flags.py` unfolds memory comparisons and updates by replacing all uses
  of the original state result. Join operands should participate through
  normal use lists; test these paths after scheduling repairs flags.
- Outgoing edge moves already refuse operations with state operands/results;
  they must not hoist joins. Empty-edge forwarding must preserve any join
  still needed by the block's effects.
- Use a scheduled MIR machine pseudo with per-operand constraints for the
  join. Explicitly skip it in `x86/emit.py`, give it zero cost in `x86/cost.py`,
  and include it in `x86/parse.py`'s opcode table. Empty assembly text alone
  is not a substitute for defining pseudo behavior across these consumers.

Tests exercise current and pressure scheduling with both allocators, and
serial/parallel construction independently. Native checks include aliasing
reads followed by writes, read-modify-write patterns, state-forwarding
intrinsics and indirect calls with stack arguments that modify memory.
Structural checks cover invokes, generated switches, traps, closed loops,
unused results, pointer-dependent reads, ordered-load boundaries and retained
memory forms, including contracted invokes and calls with stack arguments.
Negative helper tests cover retained state/data paths to the folded effects.
Static comparisons use `scripts/state_compare.py`; their results are in
[benchmark_log.md](benchmark_log.md). Runtime measurements remain separate work.
