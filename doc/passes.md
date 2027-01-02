# Running passes

`passes/run.py` wraps individual pass calls with optional IR printing, hooks,
and stop points. It does not own the pipeline or depend on a particular IR or
target. The caller decides which passes run and handles early termination.
`passes/pipeline.py` supplies generic stage descriptors and execution helpers.
`x86/passes.py` describes the x86 pipeline as named stages sharing one
IR/configuration context. The compile flow of `passes/driver.py`, which
`cg_test.py` and `llpc_backend.py` run, selects from that same list for LLVM
compilation and standalone MIR execution; see [mir_tests.md](mir_tests.md)
for capture and literal-output tests.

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
value, which may be a change flag, and uses the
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

The pipeline state, `StageContext` of `passes/stages.py`, holds the current
IR, module, policy, execution options, pass context and an emission callback;
options and policy are the target's own types, which only its stages read.
The same module builds the stages every target has and whose adapters change
what the state holds: taking debug records and pseudo probes off the LLVM
function, the transfer to generic MIR, instruction selection and emission,
each from what the target supplies. The emission callback lets the pipeline
expose emission as a pass without importing the driver. A stage the driver
must find carries a `StageRole`: the ABI plan, which MIR read back after it
needs; selection, before which the driver checks the generic phases;
`CLASSES_FINAL`, after which register classes are final for the verifier;
and emission.

## The driver and the target

`passes/driver.py` holds the compile flow, the same for every target:
`cg_function()` for an LLVM function, `cg_mir()` for parsed MIR, stage
selection, verification scheduling, reading MIR back and writing MIR where
the pipeline stops. `CGContext` holds what all functions of a run share:
output, capture and verification settings and output bookkeeping. What is the
target's reaches the flow as one `TargetDriver` record that the backend makes
and the context holds, no global and no class hierarchy: the target's
options of a run from the command line, the assembly names of globals, the
debug-information target, the pipeline, the print and parse contexts, the module target, the policies of LLVM and MIR
functions, the ABI plan, the verifier's configuration, observers, emission,
the options a capture repeats, pass aliases and the analyses of
`--print-analysis`. Every field must be filled; a target without observers
or analyses gives empty ones. The record carries the target's options for a
run as an opaque `options` object of the context.

For x86, `x86/driver.py` makes the record (`X86_DRIVER`). `X86DriverOptions`
extends `X86PipelineOptions`, the pass settings and policy overrides, with
what the x86 parts of the driver keep for a run: assembly syntax, cost and
pressure reports, the value-flow snapshot of `--check-regalloc` and the
module's exception tables. `context()` there makes a context from the fields
of both by name, as tests do. `configured_policy()` applies overrides
identically to LLVM and standalone MIR input.

## Boundaries

Each invocation proceeds in this order:

1. Print the input if requested by `print_before` or `print_before_index`.
2. Honor `stop_before` or `stop_before_index`, raising `PassPipelineStopped`
   with the input.
3. Run `hooks_before` in registration order and prepare any measurement.
4. Execute the pass and invalidate unpreserved analyses and their dependents
   (see [analysis_manager.md](analysis_manager.md)).
5. Run `hooks_after` in registration order on the result, starting with
   verification, then finish the measurement.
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
For `--regalloc-cost`, the allocation measurement keeps its original
frequency table and cost just for this invocation. The cost model
compares the two sides using the same weights and
rejects a comparison if the CFG changed.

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

## Verification points

The driver runs light graph verification after each MIR pass. Full
verification includes all operation checks and a fresh computation of
every cached analysis, as described in [analysis_manager.md](analysis_manager.md).
`Stage.full_before` and `Stage.full_after` select full boundaries. The
driver also checks observed MIR before printing, stopping or reparsing,
and at the end of a selected IR pipeline. A full failure names the stages
since the last full check. A light failure names its stage.

The light check includes reachability: from the transfer on, every block
but the exit is reachable from the entry (doc/mir_verify.md, "Control
flow"). A pass that cuts an edge removes what it orphans, with
`remove_unreachable_blocks()` of `mir/unreachable.py`.

Use `cg_test.py --verify-each` or `LLPARSE_VERIFY_EACH=1` to run full
verification at every stage. This catches invalid intermediate operations
and false preservation claims before a later pass can hide them.
Stage names, occurrences, indexes and capture points are independent of
verification levels.

## Call preparation and generic lowering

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

`llvm2mir` includes infinite-loop normalization before its after-hooks and
verification run. There is no separate `end_infinite_loops` stage: a capture
stopped after transfer already contains the never-taken exits and resumes at
`x86_rewrite_libcalls`. Standalone MIR parsing leaves its input CFG as
written.

## The x86 pipeline

`_PIPELINE` in `x86/passes.py` is the list of passes, in order, and
`cg_test.py --list-passes` prints it. "Order before selection" below goes
through the passes on generic MIR one by one, "After selection" through
the rest.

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
cleanup to a fixpoint, then recovers whole-word operations in one scan.

## Order before selection

`pipeline_stages()` in `x86/passes.py` fixes the order. The unit test driver
`lower_to_x86()` runs that list through instruction selection. It can disable
parallel loads or keep unread loads through both load cleanup and late
simplification. Tests that edit the input to selection stop just before it
with `before_selection=True`.

A new local rule belongs in an existing registry. Give it a separate
run or a new pass only for one of these reasons. The reason constrains
which side of another transformation the work belongs on. Independent
passes need not depend on their immediate neighbors.

- **A. Legality changes.** A type or operation stops being legal, or a new
  representation becomes available to consumers.
- **B. Information would be lost.** Name what a later transformation destroys.
- **C. Control flow changes.** The pass creates, redirects or removes edges.
- **D. The decision spans a function or component.** A local match lacks the
  needed facts.
- **E. Rules compete.** Name both sides and how the order resolves the
  conflict. Prefer registration order when the rules share an operation.

| Pass | Needs | Leaves | Reason for the boundary |
|---|---|---|---|
| `detach_pseudo_probes` (LLVM IR), in the same stage | an LLVM function | no calls of `llvm.pseudoprobe`; the probes kept by block for the transfer | B. Save probes before LLVM rewrites move or erase their instructions. |
| `detach_debug_records` (LLVM IR) | an LLVM function | no debug records or `llvm.dbg.*` calls; the subprogram and their variables kept for the transfer | B. Save locations and variables before rewrites remove their definitions. |
| `x86_protect_stack`, `aarch64_protect_stack` (LLVM IR) | an LLVM function with `ssp`, `sspstrong` or `sspreq` | the guard stored into a slot through `llvm.stackprotector`, compared before returns, tail calls and throwing `noreturn` calls, with a shared `__stack_chk_fail` block (llvm_transform/stack_protector.py) | C. Add guard branches and a shared failure block before transfer. |
| `expand_memset_pattern` (LLVM IR) | a repeated integer or pointer pattern | a counted loop before strength reduction, with the original count in elements | C. Split the call block, keeping successor phis. |
| `x86_strength_reduce` (LLVM IR) | LLVM GEPs in loops | loop addresses as byte offsets | D. Choose addressing formulas across loop uses while GEPs still describe the recurrences. |
| `llvm2mir` | an LLVM function | unscheduled generic MIR with state and never-taken exits for infinite loops, simplified once in reverse postorder (`simplify_transferred()`); GEPs, constant expressions, memory intrinsics and `<N x i1>` masks still there | A. Replace LLVM instructions and phis with generic operations, state and block arguments. |
| `x86_rewrite_libcalls` | generic MIR from the transfer | no `fp128` values; scalar libcalls and memcmp rewritten; remaining cold libcalls retained | A. Eliminate quad operations and expose calls before tail-return duplication. |
| `expand_vector_constants` | generic MIR | vector constants as vectors of scalar constants or GEPs, regrouping bitcasts of addresses as operations (doc/vector_legalization.md, "Constants that hold addresses") | A. Only the order before vector legalization is required. It cannot split a bitcast inside a constant. |
| `duplicate_returns_for_tail_calls` | cold sqrt calls and intact tail memory/masked calls | a `tail` call in its returning block, before its expansion, where the target's obstacle lets it jump | C, B. Duplicate returns while a returned call result is still recognizable through a phi, before boundary conversion or memory expansion. |
| `legalize_boundary_values` | a tail call's result still returned as it is | arguments and results, of the function and of its calls, of the types they cross in: registers' vectors, scalars, and pieces of a result in memory, as structs of them (doc/x86_isel.md, "Calls") | A. Express ABI pieces before splitting aggregate members. |
| `split_aggregates` | a returned phi of call results still whole, for the duplication of returns | no aggregate load, store, select, freeze or ordinary phi, except for boundary arguments and phis fed by terminator results; members taken from where they come from | A. Expose member operations, including vector members for legalization. |
| `x86_rewrite_memory_calls` | tail-return duplication complete | memory intrinsics and masked accesses expanded; rejected/target-legal calls retained | A. Expose memory operations and masks before vector legalization. |
| `legalize_x86_vectors` | the above; within it: `half` and `bfloat` held as i16 bits first (isel/half_promotion.py, doc/x86_isel.md "Half precision"), then `lower_wide_integer_bitcasts()` (the generic legalizer cannot scalarize a cast that changes lane count), then the mask pass, then `lower_masked_memory_masks()`, then `legalize_vectors()` | no `half` loads, stores, conversions or comparisons; i128-vector bitcasts as `<2 x i64>` with integer pairs; masks as integer lanes; every vector a legal piece, except at function and call boundaries | A, D. Choose legal pieces for connected operations. See below. |
| `remove_unread_loads` | vector pieces and explicit memory state | no ordinary load kept solely by dead uses | D. Trace live effects through state after splitting creates unused pieces. |
| `cse_constants` | — | shared constants and globals, which switch lowering compares by SSA identity | D. Intern equivalent constants across blocks before switch lowering compares edge values by identity. |
| `lower_x86_switches` | integer selectors of 1 to 128 bits | no `switch` left; a loop that a switch on a constant leaves with no way out gets its never-taken exit | C. Replace multiway branches and repair exits of newly closed loops. |
| `lower_x86_mir` | vectors legalized | constant expressions exposed; i128 division and conversions as runtime calls; odd-sized accesses split; dynamic allocas rounded; thread-local addresses expanded; scalar GEPs as `PtrAdd` chains with indices truncated to the index width; byte combining and store merging done | A, D. Expose wide computations and combine memory accesses across instructions. See below. |
| `lower_wide_integers` | GEPs lowered, wide bitcasts bridged, constant expressions exposed (doc/wide_integers.md) | no i65..i128 computation and no equality of wider loads; only `join_integers`/`extract_integer` pairs at calls, returns and edges | A. Keep wide integers only at supported boundaries. ABI planning checks this. |
| `lower_x86_selects` | before ABI materialization and scalar legalization | profitable FP selects, selects a profile predicts and selects of a load only they read as branch diamonds | C. Form diamonds while arm computations are still generic. |
| `split_x86_conditions` | before ABI materialization and legalization | branches and selects on `and`/`or` split | C. Split branches and select conditions before fixing ABI locations. |
| `plan_x86_abi` | LLVM types, before legalization changes them; wide integers lowered | `function.abi_plan`; boundaries of unknown types are left out of the plan | B, D. Classify the original signature and calls before assigning carriers and inserting extensions. |
| `legalize_scalar_types` | LLVM types | integers and pointers up to 64 bits on 32- or 64-bit carriers | A. Assign carriers for the supported scalar types. |
| `materialize_x86_abi` | `abi_plan` | fixed-register constraints and extensions at the boundaries | A. Install the planned constraints and extensions before legalizing the resulting operations. |
| `legalize_scalar_operations` | carrier types | target operation, constant and memory rules applied | A. Make operations on carriers selectable. |
| `sink_guarded_loads` | unscheduled generic MIR with explicit state dependencies | fixed-global reads needed only below a guard moved to its unique-entry successor, without increasing execution or extending dynamic address inputs | D. Prove dominance and memory preservation across the guard and its successor. |
| `simplify_legalized_mir` | legalized generic MIR, constant expressions, aggregates and pointer vectors lowered | no operation or PHI that InstSimplify's rules replace by an existing value or a selectable constant; what that left unused removed, unordered loads included | D. Simplify phis and operations together and trace dead uses after legalization. |
| `x86_select_instructions` | legalized operations, scalar carriers and ABI constraints | machine instructions with register constraints | A. Replace the generic instruction set with the target instruction set. |

Several passes check their own preconditions.

- The call registries in `x86_rewrite_libcalls` and
  `x86_rewrite_memory_calls` check eligibility and plan a rewrite before
  changing the call.
- `lower_x86_switches` rejects selectors wider than 128 bits and restricts
  wider-than-word cases to comparisons.
- `lower_wide_integers` diagnoses a remaining GEP, wide bitcast or
  constant expression and names the pass responsible for lowering it.
- `plan_x86_abi` calls `check_wide_integers_lowered()` on entry.
  `materialize_x86_abi` requires a plan and asserts that the call plan
  still matches.
- `sink_guarded_loads` checks dominance and uses the shared query for
  whether moving a read preserves its value.

### Generic MIR phases

`MIFunction.generic_phase` records the last type guarantee established
(`isel/phases.py`). Each milestone may repeat or advance by one, even if
it has no work. An attempt to skip a milestone or go back fails on entry.
Full verification checks the accumulated guarantees. Immediately before
selection the driver checks just these guarantees if a full check has
not already done so. Selection replaces all the generic values.

A phase belongs to the stage that establishes it, not to a pass name: a
target's pipeline marks the stage with `Stage.phase` (`passes/pipeline.py`),
and a function it compiles carries the stages' names
(`MIFunction.phase_stages`), so the phase checks name the stage that should
have run. Without a pipeline a phase goes by its description, such as
"vector legalization". The stages below are x86's.

- `llvm2mir` starts at `TRANSFERRED`. All transferred types are allowed.
- `split_aggregates` establishes `AGGREGATES_SPLIT`. No aggregate load,
  store, select, freeze or splittable block argument remains. The same
  predicates as in the splitter leave ABI values, landing pads, abnormal
  entries, dispatch blocks and arguments fed by terminator results alone.
- The target's vector legalization, x86's `legalize_x86_vectors`,
  establishes `VECTOR_PIECES`. Lane-wise results
  must be legal pieces under `type_action` with the widest registers
  available to a component. Mask comparisons leave splitting to their
  users. Explicit bitcasts between a vector and a wide integer that
  `lower_wide_integer_bitcasts` bridges through i64 lanes must be gone.
  The verifier cannot recover the original graph's choice of narrower
  pieces or the cost of unrolling it. It leaves vector operands, block
  arguments and results outside `_LANEWISE` unchecked for piece size.
  Those include ABI vectors, constants, memory operations, intrinsics and
  shuffles bridging components. It does not inspect constant expressions.
- `lower_wide_integers` establishes `WIDE_INTEGERS_LOWERED`. Operations
  using or producing integers wider than 64 bits must be boundaries that
  accept limbs, as in `check_wide_integers_lowered`. This catches a wide
  computation even if a later pass brings it back after ABI planning.
- `legalize_scalar_types` establishes `SCALAR_CARRIERS`. No argument or
  result has an `LLVMValueType` that `legalize_type` would turn into a
  carrier. Later ABI and operand extensions can build carriers of their
  own width. For example, extending an i1 return to i8 produces an 8-bit
  carrier even though an original i8 would get a 32-bit carrier.

`x86_select_instructions` requires `SCALAR_CARRIERS` and creates a new
function without a generic phase. MIR text stays independent of the
pipeline. A resume restores the phase of the last stage before its start
that establishes one.
Standalone passes on hand-built or parsed MIR leave an unknown phase
unknown and make no claims about earlier passes (doc/mir_verify.md).

### Inside vector legalization

- **A.** Expand float reductions and promote half and bfloat operations
  to a fixpoint before feature checks. The checks see the promoted types.
- **D.** `combine_loaded_bytes` needs the byte sources and the intervening
  memory effects. The first local fixpoint then handles lane extracts,
  divisibility and masks. **B.** Zero tests need the original whole-vector
  cast before `lower_wide_integer_bitcasts` replaces it with words.
  `R_INVERTED_MASK_BITS` can rewrite a mask bitcast before the zero test
  sees its user. It complements the comparison constant along with the
  mask. Testing the bits of `ne` against zero becomes testing the bits of
  `eq` against all ones. Both give the same zero test in `_MASK_TESTS`.
- **A.** Bridge wide integer bitcasts through i64 lanes before splitting
  vectors. The next fixpoint composes shuffle chains and products and
  expands intrinsics. A later iteration recognizes the high products
  exposed by overflow expansion.
- **E.** `byte_shuffle_rule` can consume a subexpression before
  `R_SERIALIZED_SCALAR_BYTES` sees the complete reconstruction. Separate
  roots make registration priority insufficient. Run byte shuffles once
  after the second fixpoint.
- **A.** `expand_vector_operations` exposes the target's expansions.
  Convert small integer lanes through dwords, then step casts through
  intermediate widths so each chunk fits a legal register piece.
  **B.** `narrow_truncated_arithmetic_rule` needs explicit truncations
  before `truncation_shuffle_rule` replaces them with shuffles.
- **D, A.** Choose mask widths across connected uses, extend boundary
  arguments and give masked memory explicit integer masks. Narrow target
  intrinsics before `legalize_vectors` chooses pieces per component.
  `R_JOIN_MOVMSK_PAIRS` needs the resulting pieces.

### Inside generic lowering on x86

- **A, C.** Normalize dynamic stack allocations and split compare-exchange
  result arguments. Saving the dynamic stack around invokes can add a
  normal-edge block. The local fold of a subtracted constant quotient
  currently runs here too. It has no separate boundary reason and could
  be a rule in the main registry.
- **D.** Merge offset and congruent arguments across incoming edges.
  Congruence excludes landing pads and abnormal entries. An arbitrary
  edge operand there stands for a value supplied at runtime.
  The main fixpoint combines x86 and generic rules, using registration
  priority where they share keys. Afterwards, trace loads left dead by
  insert removal, factor offsets across edges, scale vector inductions,
  combine byte accesses and merge stores and field copies. These decisions
  need uses, loop structure or a sequence of memory effects. Balance
  floating sums across their trees after contraction has claimed products.
- **B, E.** Keep `FREE_WIDTH_REWRITES` out of the main fixpoint.
  Narrowing byte-extraction shifts early hides the common word from
  `R_INTEGER_SLICES` and byte-access combining. Run narrowing to a
  fixpoint after word recognition. Then give `R_WIDEN_MASKED_RMW` and
  `R_TRUNCATED_FIELD` one recovery scan. Running recovery together with
  free-width narrowing can repeatedly undo the other direction.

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
  `split_edge()` is usable on a single edge. Allocation requires split
  critical edges and adds no blocks of its own: an edge's code goes in front
  of a shared branch, which allocation refuses where another successor would
  see it (doc/regalloc.md, "Edge reconciliation").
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
  prologue and pops in the epilogues (`regalloc/callee_saves.py`).
- **Edge moves** (`scheduler/edge_moves.py`) that register allocation left in
  a split edge block move in front of the predecessor's branch where that is
  free to do, so that block layout can forward the emptied block. Each hoist
  refreshes the affected register transfers. Liveness is recomputed from empty
  sets for register units that can depend on those changes, following
  predecessor paths until a transfer kills or generates the unit. AArch64
  runs the pass a second time after frame lowering: shrink-wrapped saves of
  callee-saved registers stand on the edges until then, and a move into a
  saved register cannot go above its save.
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
  In a function compiled for size, which copies none of these, a jump that
  layout left taken to a block of a lone `ret` takes a copy of it.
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
- **Zeroing call-used registers** (`x86/zero_call_used_regs.py`,
  `aarch64/zero_call_used_regs.py`, LLVM's
  `PEI::insertZeroCallUsedRegs()`): a function with
  `"zero-call-used-regs"`, clang's `-fzero-call-used-regs`, zeroes the
  caller-saved registers it used, or all of them, or its argument
  registers, in front of each return and tail call, except those the exit
  passes on. On x86 it runs last among the passes that place
  instructions, so that none of them moves a register write past the
  zeroing; on AArch64 before block merging, which shares the zeroing tails
  of returns, as later passes there only move or copy blocks and tails.
- **EVEX registers** (`x86/evex.py`): on AVX-512 targets the operands of
  instructions with an EVEX form may take xmm16 to xmm31 in allocation, and
  the instructions given one of those take their EVEX opcodes last.
- **Hot entries** (`x86/entry_alignment.py`): after that, a small function
  the profile enters very often (`hot_entry`) gets a preferred alignment of
  32 or 64 bytes where what its entries run fits that many; emission pads
  to it (doc/x86_emit.md, "Function alignment").

### Verification and grouping

Keep verification on by default in the driver and benchmark harness.
The old pass grouping experiment saved full walks. The pipeline now
checks the CFG after each MIR pass and runs full verification at
boundaries (doc/mir_verify.md). Combining unrelated passes for that
reason would make a failure harder to localize. Emission has its full
check before writing assembly.
