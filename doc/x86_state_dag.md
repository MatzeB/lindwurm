# x86 state DAG integration

Status: selection uses parallel ordinary-load groups by default. MIR parsing,
verification, scheduling, allocation, costing and emission support joins.
Compound folds with joined inputs preserve external dependencies through
`isel.mir_state.contract_load_state()`. See
[state_dag.md](state_dag.md) for the generic model and source research.

## Selection entry point and lazy resolution

`x86_select_instructions()` consumes generic MIR after legalization and
lowering. State parallelization happens during LLVM-to-MIR transfer and
memory/vector lowering. Selection follows the existing operation operands and
block edges directly, with no additional state plan. Components not reached
from exit roots are seeded separately, covering closed loops.

`_state_ref_value()` resolves block arguments, operation results and joins.
Operation results return `Forward(value)`; `_set_or_enqueue_state()` puts
those on the low-priority state worklist. A join is created and cached on
first demand, and its operands queue their contributing states. This leaves
the high-priority value worklist free to fold loads into consumers before
selecting them separately. Incoming block arguments use `_add_block_arguments()`
and the effective entry state, including ABI setup, and enqueue predecessors.

The APIs keep dependency and placement questions separate, and none reads
the order of the operation lists:

- `_state_input()` reads an operation's explicit state operand, or returns
  ARBITRARY for stateless intrinsics.
- `ctx.standing` holds the state each operation stands at
  (`isel/mir_state.py:standing_states()`), for conservative pattern
  matching. It never supplies state dependencies.
- `_set_or_enqueue_block_end()` reads the completed state from outgoing edges;
  an edge-less terminator consumes that state directly.
- Stateful terminators supply their own post-effect state to their edges.

`_isel_builtin_state()` forwards through the same resolver. `_MemoryAccess`
uses the MIR anchor's input state and keeps internal varargs and outgoing
argument accesses serial. `parallel_loads=False`, exposed as
`cg_test.py --serial-state`, retains serial construction before selection.

## Folding: preserve the external dependencies

`_match_load_address_operand()` permits a single-use load in its consumer's
block which has not already been selected. A pure consumer of a value folds
at the load. Between the load and an effect or a comparison the terminator
reads, ordinary sibling loads with identical input states may stand; serial
loads, stores, calls, atomic/volatile reads and unknown effects are barriers. The matched load
must itself be non-atomic and non-volatile. An independent immutable-memory
read with ARBITRARY input and unused output state can also be duplicated at
its users across blocks.

`load_fold_would_cycle()` follows the consumer's other data operands through
both data and state edges. It rejects dependencies on the folded load wherever
their definitions appear in the unscheduled operation list.

For an ordinary arithmetic or comparison consumer, a fold represents the load
effect: it consumes `input_state[load]` and supplies `output_state[load]`.
The group's eventual join refers to that folded operation's state output.

A consumer which itself has an effect contracts its input dependencies using
`contract_load_state(load, consumer)`. This recovers memory-form calls,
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

The helper flattens joins, replaces the consumed load output with its input
state, and follows both retained state references and MIR data operands. If a
retained dependency reaches the load, it declines the fold. Selection uses the
contracted input for this consumer and maps both folded effects to the compound
output. The original operands are unchanged.

The helper assumes a valid original DAG; it is not a replacement for general
MIR cycle verification. Target patterns remain responsible for supported
opcodes, single data uses, addresses, volatile/atomic restrictions and prior
selection. Memory updates still require the load to be the preceding effect;
indirect calls use the shared sibling-load matcher and then contract the state.

The same issue occurs for indirect calls. Their outbound argument stores
must start after the unconsumed sibling loads and before the call, without
depending on the folded callee-load output that the call itself will produce.
`_MemoryAccess.input_state` receives the contracted incoming reference for
outbound stores. Its MIR anchor remains the original call; internal memory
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
- Dynamic allocas carry memory-state dependencies through lowering. Selection
  implements the RSP changes and later threads them with `thread_stack_pointer()`;
  parallel loads must preserve both the stack and memory ordering.
- Constant-pool reads use unconstrained state and can be moved/rematerialized.
  Keep that separate from ordinary loads in the state graph; immutable-memory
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
