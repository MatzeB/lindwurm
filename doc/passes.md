# Running passes

`passes/run.py` wraps individual pass calls with optional IR printing, hooks,
and stop points. It does not own the pipeline or depend on a particular IR or
target. The caller decides which passes run and handles early termination.
`passes/pipeline.py` supplies generic stage descriptors and execution helpers.
`x86/passes.py` describes the x86 pipeline as named stages sharing one
IR/configuration context. LLVM compilation and standalone MIR execution in
`cg_test.py` select from that same list; see [mir_tests.md](mir_tests.md) for
capture and literal-output tests.

For debugging a function in a large module, `cg_test.py --function=NAME`
runs the backend only for that definition. Names are exact LLVM names without
the leading `@`; repeat the option to select multiple functions. Missing names
and declarations without definitions are errors. Parsing still reads the whole
module, and assembly output still includes module globals, so references and
attributes retain their original context. Unselected function bodies are omitted;
the output is intended for debugging and may not link on its own. Function
numbering stays the same as in a full compile. The filter also applies to pass
printing, stop points, and cost reports.

`run_pass(ctx, function, arg)` is for in-place passes. It ignores the return
value, which may be a change flag or preservation information, and uses the
mutated input for after-hooks, printing, and stopping. It returns `None`.
`run_pass_transform(ctx, function, arg)` returns the pass result and uses that
result for its after-boundary, including when it has a different type or is
`None`.

Both runners forward additional positional and keyword arguments to the pass,
for example `run_pass(ctx, x86_layout_frame, function, policy)`. Hooks, printing
and stop points still operate on the IR argument, and the original pass name is
preserved. This lets a pipeline keep target configuration separate from its IR.

## Pipeline composition

`Stage[TState]` binds a pass callable to an input selector and optional positional
and keyword argument resolvers. Its shared `run()` method calls `run_pass()`;
ordinary passes need no individual stage wrapper. Names come from the actual
pass callable. A custom execution adapter uses the same invocation runners for
transforms or additional bookkeeping, such as refreshing the policy after
instruction selection. The generic descriptor does not know the target or the
shape of the pipeline state. The x86 pipeline constructs its immutable stage
list once; argument resolvers read the current state at each invocation.
Function-level passes read data layout from their owning module, so pipeline
bindings supply target policy and execution options rather than a second layout.

`number_stages()` assigns occurrences in the complete pipeline. Each entry's
`specifier` retains that occurrence when entries are selected or reordered, so
captures resume at the correct invocation of a repeated pass (`name@2`). Stage
comparison includes the pass, verification boundary and occurrence; argument
resolvers and execution adapters do not define an entry's identity.

The x86 pipeline context holds its current IR, module, policy, execution options,
pass context and an emission callback. `X86PipelineOptions` owns the pass settings
and policy overrides; `CGContext` inherits those keyword options while retaining
CLI, capture, verification hooks and output bookkeeping. `configured_policy()`
applies overrides identically to LLVM and standalone MIR input. The emission
callback lets the pipeline expose emission as a pass without importing the driver.

## Boundaries

Each invocation proceeds in this order:

1. Print the input if requested by `print_before` or `print_before_index`.
2. Honor `stop_before` or `stop_before_index`, raising `PassPipelineStopped`
   with the input.
3. Run `hooks_before` in registration order.
4. Execute the pass.
5. Run `hooks_after` in registration order with the resulting IR.
6. Print the resulting IR if requested by `print_after` or `print_after_index`.
7. Honor `stop_after` or `stop_after_index`, raising `PassPipelineStopped`
   with the resulting IR.

Hooks receive `(context, pass_name, value)` and can query the current
`context.pass_index`. A caller can register a verifier that checks only objects
of its IR type, followed by a cost reporter. Verification thus
finishes before after-printing or stopping, and cost reporting still runs when
stopping immediately after the measured pass. Before-hooks can take snapshots
for those reports; they are skipped when the pass is stopped before execution.
Exceptions from a hook or pass propagate immediately, without running the
remaining hooks or treating the failure as a successful stop.

Hooks belong to the `PassRunContext` and apply to every pass run through it,
across functions or IR types. `CGContext` owns one such context and registers
verification and optional cost reporting once. The after-layout hook reports
final costs before emission, including a stop immediately after layout.
Each allocation's before-hook
captures its input costs; the after-hook reports them and clears the snapshot.

`PassPipelineStopped.value` is the actual object at the boundary. Callers may
print it to a separate output stream and end the current pipeline, while still
processing other functions. It is a control-flow exception, not a pass failure.

## Names and printing

`pass_name(function)` returns `function.__module__ + "." + function.__qualname__`,
falling back to `repr()` for callables without a name. The runner uses this name
for pass selection and hooks. Using `__qualname__` preserves enclosing class names
for methods and enclosing function names for nested functions. `cg_test.py` accepts these
function names in its pass options, such as
`--stop-after=x86.regalloc.x86_allocate_registers`. Dump headings use the same
names directly. Unknown names are rejected by the driver; unique leaf names
and the legacy MIR aliases resolve to these canonical qualified names.

`pass_index` counts invocations from zero across all functions sharing a
context. Both boundaries of an invocation use the same index, with headings
such as `// 0 Before x86.isel.x86_select_instructions` and
`// 0 After x86.isel.x86_select_instructions`. The counter advances when the
invocation ends, including stops and failures; a stop-before consumes an index
even though its pass body does not run.

`print_before_index` and `print_after_index` select lists of indexes;
`stop_before_index` and `stop_after_index` each select one index or `None`.
Name and index selections are combined: either match selects the boundary,
and matching both prints only once. The CLI interprets decimal digits as an
index and other arguments as names, so `--stop-after=7` targets one invocation,
while `--stop-after=x86.isel.x86_select_instructions` applies in each function.
Repeated print options may mix names and indexes.

`"*"` in `print_before` or `print_after` prints every pass at that boundary.
`cg_test.py -v` uses `print_after=["*"]`, so it includes any new pipeline passes
without maintaining a separate list of names.

Printing uses `str(value)`, so the caller installs the relevant IR printers.
The runner preserves a printer's trailing newline without adding a blank line.
Printing goes to `print_out` (stderr by default); the caller owns the stream.

## Merged passes

`cg_test.py` verifies every MIR result (`verify_mir()`, the first after-hook),
and `llpc` and `scripts/bench.py` compile through it. For the small passes of
the pipeline, verifying a result is a larger walk than the pass itself, and
most passes' own walks have nothing to share: each collects the operations it
rewrites, iterates to a fixpoint, or walks in an order of its own (postorder,
the dominator tree, uses backwards), and each needs what the one before it
left. Fusing their loops would change the order in which they create and
name blocks, and the assembly with it. A merged pass therefore runs its
passes one after the other, unchanged, and verifies once, after the last.
The x86 call-preparation stages each use `isel.rewrite.rewrite_calls` to
collect calls and dispatch registered callbacks. `x86_rewrite_libcalls`
rewrites the math intrinsics that change while their types are whole
(isel/math_intrinsics.py), lowers `fp128` (isel/quad.py), then runs scalar libcalls and memcmp; `expand_vector_constants` and `duplicate_returns_for_tail_calls` follow it, then
`legalize_boundary_values` (x86/isel/boundary_values.py) and
`split_aggregates` (isel/aggregates.py), which need neither;
`x86_rewrite_memory_calls` then expands memory intrinsics and masked accesses.
This boundary lets return duplication see the cold sqrt calls and intact
memory calls with tail markers. Each stage runs its families one after the
other, a snapshot each, which keeps their expansion and block-naming order
(doc/isel.md, "Registered rewrites").
The registry and its generic runners live in `isel/rewrite.py`; the x86
stages and policy selection live in `x86/isel/call_rewrites.py`. The operation
runner uses per-block snapshots and can repeat whole-function scans to a
fixpoint; each call-preparation stage uses a single call snapshot.
Captures name the appropriate x86 stage.
`lower_x86_mir` runs its preparation steps, then `rewrite_generic_mir` with
one registry of the x86 lowering rules, thread-local addresses and the
generic rules, to one fixpoint; there is no separate generic rewrite stage.
Where both sets have rules for a key, the lowering rules come first, as
when they ran to their own fixpoint before (doc/x86_isel.md).

`merged(*stages)` from `passes/pipeline.py` builds one: every stage but the
last has `Stage.verified` False. While such a stage runs, `verify_mir()`
leaves its result to the next one and remembers the pass in
`CGContext.unverified`, so a failure names every pass since the last check
(`Function check failed: after a, b, c`). What a debugging run looks at is
still verified first:

- An after-boundary that prints or stops (`boundary_selected()` in
  `passes/run.py`) verifies there.
- A pass that prints its input verifies the waiting result before it runs
  (`verify_before_printing()`).
- `_run_stages()`, the stage loop of both the LLVM and the MIR driver,
  verifies what is left when the stages end (`--run-pass` of one stage of
  a merged pass) or stop before the next pass.

Every pass keeps its own stage, name and index, so `--run-pass`,
`--start-*`, `--stop-*`, `--print-*` and captures are unchanged.

What a merged pass leaves between its passes is not checked in a default
run, and a later pass of it can hide what an earlier one broke: the
undefined source that `x86_break_false_dependencies` put into xmm31 was
outside its VEX opcode's class until `x86_use_evex_forms` gave the
instruction its EVEX one, and the check after that saw nothing wrong.
`cg_test.py --verify-each` (`CGContext.verify_each`, by default on when
`LLPARSE_VERIFY_EACH` is set and not `0`) verifies every pass result
again, and a failure names its one pass. It is off by default, in the
test suite and benchmark compiles as well, since it doubles the verifier's
share of compile time: an option for debugging, which
`LLPARSE_VERIFY_EACH=1 scripts/test.sh` gives every `.mi` and `.t` test,
and `-c llpc@--verify-each` of `scripts/bench.py` a benchmark compile.

The merged passes are `x86_rewrite_libcalls`, `expand_vector_constants`,
`duplicate_returns_for_tail_calls`, `legalize_boundary_values`,
`split_aggregates` and `x86_rewrite_memory_calls`, `remove_unread_loads` with `cse_constants`, the
generic lowering (`lower_x86_mir` to `split_x86_conditions`), the ABI and
scalar legalization and guarded-load sinking (`plan_x86_abi` to
`sink_guarded_loads`),
`x86_layout_frame` with `x86_prologue_epilogue`, and what runs after the
frame is lowered (`x86_duplicate_indirect_branches` to
`x86_align_hot_entry`), whose check is the last before emission.
Vector legalization, switch lowering, the late simplification and every
pass from instruction selection to `hoist_edge_moves` stay verified on
their own: they are large,
and each is the boundary where a failure is easiest to place. Generic
lowering and legalization are verified apart for the same reason, the
change of types between them.

`llvm2mir` includes infinite-loop normalization before its after-hooks and
verification run. There is no separate `end_infinite_loops` stage: a capture
stopped after transfer already contains the never-taken exits and resumes at
`x86_rewrite_libcalls`. Standalone MIR parsing leaves its input CFG as
written.

## The x86 pipeline

`_PIPELINE` in `x86/passes.py` is the list of passes, in order, and
`cg_test.py --list-passes` prints it. A `merged(...)` group there is a merged
pass, whose result is checked once, after the last of its passes (above);
every other MIR pass result is checked by `check_function()` from
`mir/verify.py`. "Order before selection" below goes through the passes on
generic MIR one by one, "After selection" through the rest.

`llvm2mir` separates ordinary, builtin and inline-assembly calls (including
explicit builtin/assembly branch-call kinds), and normalizes infinite loops
before returning; there is no separate normalization stage. The two stages
in `x86/isel/call_rewrites.py` use `isel/rewrite.py:rewrite_calls` with
separate registries: scalar libcalls then memcmp, followed by tail-return duplication,
then memory intrinsics and masked accesses. Return duplication sees the cold
sqrt calls and tail memory calls before expansion. Unread-load removal remains
separate. `isel/rewrite.py` supplies ordered operation/callee rules
and their runners, `apply_rewrites()` with optional whole-function fixpoint
scans among them; `lower_x86_mir` runs `rewrite_generic_mir` with
`x86_rewrites(policy)`, x86's lowering rules and the generic `R_*` rules
in one registry (`rewrites_of()`), and the rule bodies build with
`isel/generic_build.py`. After whole-word memory and slice combining,
`lower_x86_mir` runs the target's free-width demotion and its cast/comparison
cleanup in a final fixpoint before instruction selection.

## Order before selection

`pipeline_stages()` in `x86/passes.py` fixes the order of the MIR passes before
instruction selection, and `x86/isel/lowering.py:lower_to_x86()` repeats it
for unit tests. No pass records on the function that it has run (the
`Property` values start with scheduling), so what follows is enforced by
that order, by the passes rejecting what an earlier pass should have
removed, and by the checks in the last column.

| Pass | Needs | Leaves | Enforced |
|---|---|---|---|
| `detach_pseudo_probes` (LLVM IR), in the same stage | an LLVM function | no calls of `llvm.pseudoprobe`; the probes kept by block for the transfer | runs before anything looks at instructions, so that probes change no code (doc/pseudo_probes.md) |
| `detach_debug_records` (LLVM IR) | an LLVM function | no debug records or `llvm.dbg.*` calls; the subprogram and their variables kept for the transfer | runs first, so no pass sees records as uses (doc/debug_info.md) |
| `x86_protect_stack` (LLVM IR) | an LLVM function with `ssp`, `sspstrong` or `sspreq` | the guard stored into a slot through `llvm.stackprotector`, compared before returns, tail calls and throwing `noreturn` calls, with a shared `__stack_chk_fail` block (llvm_transform/stack_protector.py) | runs before the transfer, which selection's marking of the slot needs |
| `x86_strength_reduce` (LLVM IR) | LLVM GEPs in loops | loop addresses as byte offsets | runs before the transfer |
| `llvm2mir` | an LLVM function | unscheduled generic MIR with state and never-taken exits for infinite loops, simplified once in reverse postorder (`simplify_transferred()`); GEPs, constant expressions, memory intrinsics and `<N x i1>` masks still there | every reachable block reaches an end (doc/infinite_loops.md) |
| `x86_rewrite_libcalls` | generic MIR from the transfer | no `fp128` values; scalar libcalls and memcmp rewritten; remaining cold libcalls retained | registry callbacks check eligibility and plan before mutation |
| `expand_vector_constants` | generic MIR | vector constants as vectors of scalar constants or GEPs, regrouping bitcasts of addresses as operations (doc/vector_legalization.md, "Constants that hold addresses") | runs before vector legalization, which splits both |
| `duplicate_returns_for_tail_calls` | cold sqrt calls and intact tail memory/masked calls | a `tail` call in its returning block, before its expansion | order between the two rewrite stages |
| `legalize_boundary_values` | a tail call's result still returned as it is | arguments and results, of the function and of its calls, of the types they cross in: registers' vectors, scalars, and pieces of a result in memory, as structs of them (doc/x86_isel.md, "Calls") | runs before `split_aggregates`, which connects the conversions to the members |
| `split_aggregates` | a returned phi of call results still whole, for the duplication of returns | no load, store, select, freeze or phi of a struct or array, but phis of what a terminator returns; members taken from where they come from | runs before vector legalization, which splits vectors that were members |
| `x86_rewrite_memory_calls` | tail-return duplication complete | memory intrinsics and masked accesses expanded; rejected/target-legal calls retained | registry callbacks check eligibility and plan before mutation |
| `legalize_x86_vectors` | the above; within it: `half` and `bfloat` held as i16 bits first (isel/half_promotion.py, doc/x86_isel.md "Half precision"), then `lower_wide_integer_bitcasts()` (the generic legalizer cannot scalarize a cast that changes lane count), then the mask pass, then `lower_masked_memory_masks()`, then `legalize_vectors()` | no `half` loads, stores, conversions or comparisons; i128-vector bitcasts as `<2 x i64>` with integer pairs; masks as integer lanes; every vector a legal piece, except at function and call boundaries | order within `legalize_x86_vectors()`; `lower_wide_integers` names a leftover wide bitcast |
| `cse_constants` | — | shared constants and globals, which switch lowering compares by SSA identity | order (a missed sharing costs code, not correctness) |
| `lower_x86_switches` | integer selectors of 1 to 64 bits | no `switch` left; a loop that a switch on a constant leaves with no way out gets its never-taken exit | raises on wider selectors |
| `lower_x86_mir` | vectors legalized | constant expressions exposed; i128 division and conversions as runtime calls; odd-sized accesses split; dynamic allocas rounded; thread-local addresses expanded; scalar GEPs as `PtrAdd` chains with indices truncated to the index width; byte combining and store merging done | order |
| `lower_wide_integers` | GEPs lowered, wide bitcasts bridged, constant expressions exposed (doc/wide_integers.md) | no i65..i128 computation and no equality of wider loads; only `join_integers`/`extract_integer` pairs at calls, returns and edges | raises on a leftover GEP, wide bitcast or constant expression, naming the pass that removes it |
| `lower_x86_selects` | before ABI materialization and scalar legalization | profitable FP selects, selects a profile predicts and selects of a load only they read as branch diamonds | order |
| `split_x86_conditions` | before ABI materialization and legalization | branches and selects on `and`/`or` split | order |
| `plan_x86_abi` | LLVM types, before legalization changes them; wide integers lowered | `function.abi_plan`; boundaries of unknown types are left out of the plan | `check_wide_integers_lowered()` at entry |
| `legalize_scalar_types` | LLVM types | integers and pointers up to 64 bits on 32- or 64-bit carriers | order |
| `materialize_x86_abi` | `abi_plan` | fixed-register constraints and extensions at the boundaries | raises without a plan; asserts a stale call plan |
| `legalize_scalar_operations` | carrier types | target operation, constant and memory rules applied | order |
| `sink_guarded_loads` | unscheduled generic MIR with explicit state dependencies | fixed-global reads needed only below a guard moved to its unique-entry successor, without increasing execution or extending dynamic address inputs | dominance and shared read-preservation query |
| `simplify_legalized_mir` | legalized generic MIR, constant expressions, aggregates and pointer vectors lowered | no operation or PHI that InstSimplify's rules replace by an existing value or a selectable constant; what that left unused removed, unordered loads included | order; it materializes none of those (doc/generic_simplify.md, "In the pipeline") |

Where a precondition fails without such a check, the failure is quiet: an
unlowered i128 value would keep its LLVM type through scalar legalization,
and its calls would stay out of the ABI plan, which is why `plan_x86_abi`
checks for one. A check for legal vectors at the same point is not made:
vectors wider than a register stay legitimately at function and call
boundaries and in the values that feed them. `lower_to_x86()` lacked
`lower_wide_integers` until that check found it; it still omits
`cse_constants`. Building both pipelines from one list would end that drift.

## After selection

The surrounding passes and callee-save value model make allocation tractable:

- **Critical edge splitting** gives each critical edge its own block. A
  terminator with two targets otherwise has to set up both targets' block
  arguments before branching, and those copies collide. It runs before placement, so a value
  used on one edge only can sink into that edge's block. Which edges are critical is in
  `ir/critical_edges.py`, the splitting in `ir/mutate.py` (`split_edge()`,
  `split_edges()`); `mir/critical_edges.py` supplies block naming, and
  callers add jump instructions to the returned blocks. The pass splits
  edges in discovery order and inserts the new blocks in a linear pass over
  the function's block order.
  `split_edge()` is usable on a single edge. After allocation, conflicting
  transfers on noncritical edges also get a private block: even a destination
  with one predecessor can need registers its sibling still reads.
- **Code placement** decides the block of every operation that is free to
  move: up to the deepest definition among its operands, CSE over the whole
  function, then down to the cheapest block above all uses. Optional bounded
  demand placement (disabled by default) may make copies on alternative paths
  when that reduces execution frequency, with the single-definition result as
  fallback. Instruction selection therefore need not care where it puts a
  constant. Whatever threads state is pinned. A target can pass a `CSEPolicy`
  that says which different instructions compute the same. An earlier generic
  constant CSE pass shares scalar constants and globals before switch lowering.
- **Cmov conversion** (`x86/cmov_conversion.py`, LLVM's X86CmovConversion)
  turns CMOV groups of innermost loops into branches where that shortens the
  loop's critical path by enough to pay for some mispredictions. It runs
  after placement, whose CSE gives the CMOVs of one comparison one flags
  value, and keeps critical edges split.
- **Scheduling** orders each block for low register pressure with libfirm's
  Sethi-Ullman based normal scheduler, reads the old value of a loop-carried
  block argument before computing the next one, and repairs flag lifetimes;
  the pressure scheduler (`scheduler/pressure.py`) then reorders that result
  by tracked liveness per register bank. Last, a flag producer whose other
  results are unused moves ahead of the work its reader also waits for
  (`scheduler/flag_producers.py`).
- **Reassociation** (`ir_transform/reassociate.py`, LLVM's MachineCombiner
  reassociation) swaps an operand of a sum with one of the sum feeding it,
  `(a + b) + c` to `(a + c) + b`, where `b` is ready later or carries a
  recurrence. It can move a pure inner operation down when its new input
  is scheduled later (doc/reassociation.md).
- **Callee-saved registers** arrive as fixed-register entry arguments and feed
  fixed-register operands on every return. They are ordinary SSA values: the
  allocator spills them under pressure, carries their stack slots across
  blocks, and reloads them into their original registers at the return.
  A spill slot that only ever holds such a value becomes a push in the
  prologue and pops in the epilogues (`x86/callee_saves.py`).
- **Edge moves** (`scheduler/edge_moves.py`) that register allocation left in
  a split edge block move in front of the predecessor's branch where that is
  free to do, so that block layout can forward the emptied block. Each hoist
  refreshes the affected register transfers. Liveness is recomputed from empty
  sets for register units that can depend on those changes, following
  predecessor paths until a transfer kills or generates the unit.
- **SETCC spill stores** (`x86/setcc_spill.py`) store a spilled boolean
  with `setcc` into its slot and read the slot byte-wide (doc/x86_isel.md).
  They come after the allocator's value flow check, which knows the
  boolean as the `setcc` register result, and before frame layout, which
  then places one-byte slots.
- **Frame layout** assigns rsp-relative offsets to the stack objects that
  spilling created, decides which callee-saved registers the prologue pushes
  (their slots go at the top of the frame), and the `sub rsp` for the rest.
  Private spill slots and proven direct-access locals with noninterfering
  contents share offsets by default;
  `--no-stack-coloring` disables sharing in `cg_test.py` and `llpc`.
  The most frequently accessed bytes go nearest the addressing register,
  for one-byte displacements.
- **Prologue/epilogue lowering** replaces `FrameSetup` with the pushes and a
  `sub rsp`, and inserts the `add rsp` and pops before returns and tail calls,
  removing the spills and reloads they replace. With a frame pointer, RBP is
  pushed first and set from RSP before other saves; the final epilogue pop
  restores it. Dynamic-stack teardown finds the pushes from RBP. Their RSP,
  EFLAGS, and state values participate in normal MIR verification and costing.
- **Tail duplication** (`scheduler/tail_duplication.py`, LLVM's
  TailDuplicator) copies small blocks that return into the predecessors
  that jump to them: right after critical edge splitting the joins of
  values, so each path returns its own values without join copies, and
  again after the epilogue is in place, any return of at most two
  instructions. After block layout, a jump to a block of two instructions
  that jumps on, where layout left the jump taken, takes a copy of it, and
  so does one to a block in a loop of up to six instructions that ends in
  a conditional branch, from a predecessor at least a quarter as frequent.
- **Block merging** (`scheduler/block_merging.py`, after LLVM's
  BranchFolder) keeps one copy of blocks that emit the same
  instructions and lead to the same blocks: the edge blocks of branches
  that bring a join the same values, copied returns, repeated traps. It
  needs registers assigned and the frame lowered, and runs behind the last
  pass that adds instructions to blocks; the kept block gets arguments
  where the copies read different values from one register. Blocks that
  only end in the same instructions share that tail where the jump to it
  hardly ever runs: rare blocks outside loops, such as error exits with the
  same cleanup and epilogue (doc/block_merging.md).
- **Block layout** (`scheduler/block_layout.py`, libfirm's greedy algorithm)
  runs after frame layout as an in-place pass. It reorders the function blocks,
  rewrites forwarding edges and their arguments, removes unreachable and safe
  jump-only blocks, and sets `BLOCKS_LAYOUTED`. The emitter consumes that order
  and inverts a conditional branch whose taken target comes next. Cost estimates
  discount fallthroughs only once the property is set. Layout also aligns hot
  loop blocks that are mostly entered by a jump, as LLVM does, through
  `MIBlockProperties` in `Block.properties`; the MIR prints it as `align=16`.
- **Loop bodies after allocation** (`scheduler/loop_order.py`, behind
  `--loop-latency-order`, on by default when tuning for Zen 5) reorders each block that branches
  to itself by earliest start, its registers fixed: no copies, no spills,
  the same instructions. It needs registers assigned and runs after layout
  and tail duplication, before false dependencies, which measure their
  distances in the final order (doc/scheduling.md, "Loop bodies after
  allocation").
- **False dependencies** (`scheduler/false_dependencies.py`, LLVM's
  BreakFalseDeps) run after layout: an instruction writing only part of its
  register, such as `cvtsi2sd`, gets a zeroing `xorps` in front where the
  register was written less than 64 instructions before on some path.
- **Zeroing call-used registers** (`x86/zero_call_used_regs.py`, LLVM's
  `PEI::insertZeroCallUsedRegs()`): a function with
  `"zero-call-used-regs"`, clang's `-fzero-call-used-regs`, zeroes the
  caller-saved registers it used, or all of them, or its argument
  registers, in front of each return and tail call, except those the exit
  passes on. It runs last among the passes that place instructions, so
  that none of them moves a register write past the zeroing.
- **EVEX registers** (`x86/evex.py`): on AVX-512 targets the operands of
  instructions with an EVEX form may take xmm16 to xmm31 in allocation, and
  the instructions given one of those take their EVEX opcodes last.
- **Hot entries** (`x86/entry_alignment.py`): after that, a small function
  the profile enters very often (`hot_entry`) gets a preferred alignment of
  32 or 64 bytes where what its entries run fits that many; emission pads
  to it (doc/x86_emit.md, "Function alignment").
