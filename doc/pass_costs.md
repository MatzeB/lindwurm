# Comparing assembly generation by pass

The unit of comparison is a whole module of textual LLVM IR. Use the same
input bytes, CPU and tuning attributes, static relocation and assembly output
for both commands. The reference pipeline is the LLVM 23 release build of
`llc -O2 -debug-pass=Structure` for x86-64. Lindwurm uses the dist build
of `cg_test`. The table below also serves as the registry for the measurement
script. Its names come from the timer reports and `driver::STAGES`.
An empty cell means the compiler exposes no separate matching timer.

## Accounting

* Use the wall column of `-time-passes` and the elapsed times from
  `LLPARSE_TIMING=1` for the additive breakdown. Also measure whole-process
  user CPU time and cycles with timers on and off. Include the residual to
  measured elapsed time for process startup, uninstrumented work, printing
  the timer report, teardown and rounding. LLVM prints seconds to four
  decimal places. A printed zero can mean less than half a tick.
* Count the LLVM IR Parsing group and the Pass execution timing report
  once. Sum repeated instances including numbered suffixes such as
  `Greedy Register Allocator #2`. The module, function and loop pass
  managers are containers. LLVM also calls `verifyModule` directly before
  running the pipeline. Estimate this call from the median paired
  difference in elapsed time between untimed runs with and without
  `-disable-verify`, less the two timed `Module Verifier` instances that
  also disappear. Keep the signed estimate even when noise dominates it.
  The verification subtotal excludes checks inseparable from parsing.
  Release llc does not run a machine verifier by default. Lindwurm verifies
  the parsed module inside the parser and runs its full MIR check, including
  the independent analysis audit, after allocation.
* `CodeGen Prepare` belongs to selection here. LLVM's **Instruction
  Selection and Scheduling** group is nested in `X86 DAG->DAG Instruction
  Selection`. Move just `Instruction Scheduling` and `Instruction Scheduling
  Cleanup` out of that parent into DAG scheduling. Leave `Instruction
  Creation` (DAG to machine instructions) in selection. Show `DAG Combining 1`,
  `Type Legalization`, `DAG Combining after legalize types`, `Vector Legalization`,
  `Type Legalization 2`, `DAG Combining after legalize vectors`, `DAG Legalization`,
  `DAG Combining 2`, `Instruction Selection` and the balance of that parent as
  detail only. Likewise the LLVM Register Allocation timer group is nested
  in the allocator. Scheduling total is a subtotal of DAG, machine and
  post-RA scheduling. A scheduled pass in the pipeline can do no work.
* Separate LSR from the shared IR analyses, including scalar evolution and
  induction variable users. Count machine dominance, loops, block frequencies
  and other shared analyses once in their own row. Live variables, intervals,
  slot indexes, bundles, spill placement and register matrices belong to
  allocation. These are accounting choices, since some passes also use those
  results before allocation. Lindwurm charges analysis construction to the
  requester and subsequent hits to their callers. Never add an estimate of
  their cost a second time.
* Placement includes early machine LICM, sinking and CSE because Lindwurm
  combines all three with placement. Post-allocation motion is a separate
  row. Lindwurm colors stack slots during frame layout. Subtract its nested
  `(stack coloring)` timer from frame layout. The allocation subtotal
  includes this timer, stack SSA and edge moves, and register allocation.
  LLVM includes stack slot coloring in its register allocation row.
  Emission includes module data. Debug records and probe processing also
  run inside other passes, especially the assembly writers.

## Comparing the work inside the timers

In the nine-input comparison at `7cc8d1192` (Haswell tuned for znver4,
static relocation), the sums of five-run median wall times were 1,196 ms
for parsing against 435 ms in llc, and 779 ms for assembly and module data
against 248 ms. The timers cover different work.

* Both parsers start after obtaining the input buffer. Lindwurm checks the
  whole module inside the parser. Its verifier accounted for about 296 ms
  by cycle sampling. LLVM reports its pipeline verifiers separately and
  calls `verifyModule` outside the timers. Removing the sampled verifier
  from Lindwurm's parsing row leaves about 900 ms against 435 ms.
* Lindwurm computes unwind rows during emission (about 262 ms). LLVM
  prepares CFI instructions in earlier passes. LLVM's printer timer also
  excludes module finalization. Removing unwind row construction and the
  3 ms module data timer leaves about 513 ms against 248 ms. Lindwurm
  writes the completed buffer outside its timer. LLVM streams assembly
  during printing.

These narrower comparisons both give about 2.07 times llc. They describe
the timer boundaries only. Keep the full costs in the additive breakdown.

The fourth comparison at `9efba8f40` measured 1,054.5 ms for parsing
against 435.6 ms in llc. LLVM's separate direct verifier estimate was
160.1 ms and its timed verifier passes took 235.8 ms. Including both gives
831.5 ms on the LLVM side, though the checks and their frequency differ.

The reader changes through `342b4220b` preserve those boundaries. Scanning,
local slot decoding, ordinary links, ordered forward fixups, intrinsic
inference and full module verification all run under `(parse LLVM)`.
Dropping the input buffer is outside the timer. The parsing row then adds
`(shrink LLVM tables)`. For paired comparisons, keep the verification work
in the total and remeasure it before estimating a parsing-only subtotal.

## Pass names

| Group | llc | Lindwurm |
|---|---|---|
| Parsing | `Parse IR` | `(parse LLVM)`<br>`(shrink LLVM tables)` |
| Direct module verification | estimated | — |
| Pipeline IR verification | `Module Verifier` | — |
| Shared IR analyses | `Assumption Cache Tracker`<br>`Basic Alias Analysis (stateless AA impl)`<br>`Block Frequency Analysis`<br>`Branch Probability Analysis`<br>`Dominator Tree Construction`<br>`Function Alias Analysis Results`<br>`Induction Variable Users`<br>`Lazy Block Frequency Analysis`<br>`Lazy Branch Probability Analysis`<br>`Library Function Lowering Analysis`<br>`Natural Loop Information`<br>`Post-Dominator Tree Construction`<br>`Profile summary info`<br>`Runtime Library Function Analysis`<br>`Scalar Evolution Analysis`<br>`Scoped NoAlias Alias Analysis`<br>`Target Library Information`<br>`Target Transform Information`<br>`Type-Based Alias Analysis` | — |
| Loop strength reduction | `Loop Strength Reduction` | `x86.strength_reduction.x86_strength_reduce` |
| IR preparation | `Canonicalize Freeze Instructions in Loops`<br>`Canonicalize natural loops`<br>`Constant Hoisting`<br>`Exception handling preparation`<br>`Expand Atomic instructions`<br>`Expand IR instructions`<br>`Expand indirectbr instructions`<br>`Expand reduction intrinsics`<br>`Insert stack protectors`<br>`Interleaved Access Pass`<br>`Partially inline calls to library functions`<br>`Pre-ISel Intrinsic Lowering`<br>`Prepare inline asm insts`<br>`Remove unreachable blocks from the CFG`<br>`Replace intrinsics with calls to vector library`<br>`Scalarize Masked Memory Intrinsics`<br>`X86 Partial Reduction` | `x86.stack_protector.x86_protect_stack` |
| Instruction selection | `CodeGen Prepare`<br>`X86 DAG->DAG Instruction Selection`<br>`Finalize ISel and expand pseudo-instructions`<br>`Argument Stack Rebase`<br>`Local Dynamic TLS Access Clean-up`<br>`X86 PIC Global Base Reg Initialization` | `isel.llvm2mir.llvm2mir`<br>`x86.isel.call_rewrites.x86_rewrite_libcalls`<br>`isel.vector_constants.expand_vector_constants`<br>`isel.tail_returns.duplicate_returns_for_tail_calls`<br>`x86.isel.boundary_values.legalize_boundary_values`<br>`isel.aggregates.split_aggregates`<br>`x86.isel.call_rewrites.x86_rewrite_memory_calls`<br>`x86.isel.vector_legalize.legalize_x86_vectors`<br>`isel.unread_loads.remove_unread_loads`<br>`isel.cse.cse_constants`<br>`x86.isel.lower_switch.lower_x86_switches`<br>`x86.isel.lower_generic.lower_x86_mir`<br>`isel.wide_integers.lower_wide_integers`<br>`x86.isel.lower_selects.lower_x86_selects`<br>`x86.isel.branch_conditions.split_x86_conditions`<br>`x86.isel.abi_phases.plan_x86_abi`<br>`isel.legalize.legalize_scalar_types`<br>`x86.isel.abi_phases.materialize_x86_abi`<br>`isel.legalize.legalize_scalar_operations`<br>`isel.guarded_loads.sink_guarded_loads`<br>`isel.generic_simplify.simplify_legalized_mir`<br>`x86.isel.x86_select_instructions` |
| DAG scheduling | `Instruction Scheduling`<br>`Instruction Scheduling Cleanup` | — |
| Machine analyses | `Lazy Machine Block Frequency Analysis`<br>`Machine Block Frequency Analysis`<br>`Machine Branch Probability Analysis`<br>`Machine Cycle Info Analysis`<br>`Machine Dominance Frontier Construction`<br>`Machine Natural Loop Construction`<br>`Machine Trace Metrics`<br>`MachineDominator Tree Construction`<br>`MachinePostDominator Tree Construction`<br>`Reaching Definitions Analysis` | — |
| Placement | `Early Machine Loop Invariant Code Motion`<br>`Machine Common Subexpression Elimination`<br>`Machine code sinking` | `x86.passes.x86_place_operations` |
| Machine SSA optimizations | `Early If-Conversion`<br>`Early Tail Duplication`<br>`Live Range Shrink`<br>`Machine InstCombiner`<br>`Optimize machine instruction PHIs`<br>`Peephole Optimizations`<br>`Remove dead machine instructions`<br>`X86 Avoid Store Forwarding Blocks`<br>`X86 Domain Reassignment Pass`<br>`X86 DynAlloca Expander`<br>`X86 EFLAGS copy lowering`<br>`X86 Fixup SetCC`<br>`X86 LEA Optimize`<br>`X86 Optimize Call Frame`<br>`X86 cmov Conversion` | `x86.combine.x86_combine`<br>`x86.passes.x86_split_critical_edges`<br>`x86.passes.x86_duplicate_return_blocks`<br>`x86.cmov_conversion.x86_convert_cmovs`<br>`ir_transform.reassociate.reassociate_scheduled`<br>`x86.setcc.widen_setcc` |
| Machine scheduling | `Machine Instruction Scheduler` | `x86.passes.x86_schedule` |
| Register allocation | `Bundle Machine CFG Edges`<br>`Default Regalloc Eviction Advisor`<br>`Default Regalloc Priority Advisor`<br>`Detect Dead Lanes`<br>`Eliminate PHI nodes for register allocation`<br>`Greedy Register Allocator`<br>`Init Undef Pass`<br>`Live Interval Analysis`<br>`Live Register Matrix`<br>`Live Stack Slot Analysis`<br>`Live Variable Analysis`<br>`Process Implicit Definitions`<br>`Register Allocation Pass Scoring`<br>`Register Coalescer`<br>`Remove unreachable machine basic blocks`<br>`Rename Disconnected Subregister Components`<br>`Slot index numbering`<br>`Spill Code Placement Analysis`<br>`Stack Slot Coloring`<br>`Two-Address instruction pass`<br>`Virtual Register Map`<br>`Virtual Register Rewriter` | `x86.regalloc.x86_allocate_registers` |
| Full MIR verification | — | `(verify)` |
| Stack SSA and edge moves | — | `x86.stack_ssa.x86_reconstruct_stack_contents`<br>`scheduler.edge_moves.hoist_edge_moves`<br>`x86.setcc_spill.store_spilled_setcc` |
| Stack coloring | — | `(stack coloring)` |
| Frame and prologue | `Local Stack Slot Allocation`<br>`Merge disjoint stack slots`<br>`Prologue/Epilogue Insertion & Frame Finalization`<br>`Shrink Wrapping analysis`<br>`Stack Frame Layout Analysis` | `x86.frame.x86_layout_frame`<br>`x86.prologue_epilogue.x86_prologue_epilogue` |
| Late placement | `Machine Loop Invariant Code Motion`<br>`PostRA Machine Sink` | — |
| Late machine passes | `BreakFalseDeps`<br>`Compressing EVEX instrs when possible`<br>`Machine Copy Propagation Pass`<br>`Machine Late Instructions Cleanup Pass`<br>`Post-RA pseudo instruction expansion pass`<br>`X86 Byte/Word Instruction Fixup`<br>`X86 Execution Dependency Fix`<br>`X86 Fixup Inst Tuning`<br>`X86 Fixup Vector Constants`<br>`X86 LEA Fixup`<br>`X86 insert wait instruction`<br>`X86 pseudo instruction expansion pass`<br>`X86 vzeroupper inserter` | `x86.late_combine.x86_late_combine`<br>`x86.vzeroupper.x86_insert_vzeroupper`<br>`x86.false_dependencies.x86_break_false_dependencies`<br>`x86.evex.x86_use_evex_forms` |
| Branch folding and duplication | `Control Flow Optimizer`<br>`Tail Duplication` | `x86.passes.x86_duplicate_indirect_branches`<br>`x86.passes.x86_duplicate_return_blocks@2`<br>`x86.passes.x86_merge_identical_blocks`<br>`x86.passes.x86_duplicate_branch_tails`<br>`x86.passes.x86_duplicate_jump_targets`<br>`x86.passes.x86_duplicate_bare_returns` |
| Post-RA scheduler | `Post RA top-down list latency scheduler` | — |
| Block layout and alignment | `Branch Probability Basic Block Placement`<br>`X86 Atom pad short functions` | `scheduler.block_layout.layout_blocks`<br>`x86.loop_order.x86_order_loop_bodies`<br>`x86.entry_alignment.x86_align_hot_entry` |
| Assembly and module data | `X86 Assembly Printer` | `x86.emit.x86_emit_function`<br>`(emit module data)` |
| Debug and probes | `Assignment Tracking Analysis`<br>`Check CFA info and insert CFI instructions if needed`<br>`Debug Variable Analysis`<br>`Live DEBUG_VALUE analysis`<br>`Pseudo Probe Inserter`<br>`Remove Redundant DEBUG_VALUE analysis` | `isel.debug_records.detach_debug_records` |
| LLVM support and cleanup | `Free MachineFunction`<br>`Machine Module Information`<br>`Machine Optimization Remark Emitter`<br>`Optimization Remark Emitter`<br>`Remove Loads Into Fake Uses`<br>`Target Pass Configuration`<br>`Unpack machine instruction bundles` | — |
| LLVM special lowering | `Analyze Machine Code For Garbage Collection`<br>`Contiguously Lay Out Funclets`<br>`Create Garbage Collector Module Metadata`<br>`Fixup Statepoint Caller Saved`<br>`Implement the 'patchable-function' attribute`<br>`Insert KCFI indirect call checks`<br>`Insert XRay ops`<br>`Insert fentry calls`<br>`Instrument function entry/exit with calls to e.g. mcount() (post inlining)`<br>`Lower AMX intrinsics`<br>`Lower AMX type for load/store`<br>`Lower Garbage Collection Instructions`<br>`Machine Sanitizer Binary Metadata`<br>`ObjC ARC contraction`<br>`Safe Stack instrumentation pass`<br>`Shadow Stack GC Lowering`<br>`StackMap Liveness Analysis`<br>`Tile Register Configure`<br>`Tile Register Pre-configure`<br>`X86 FP Stackifier`<br>`X86 Indirect Branch Tracking`<br>`X86 Indirect Thunks`<br>`X86 Load Value Injection (LVI) Load Hardening`<br>`X86 Load Value Injection (LVI) Ret-Hardening`<br>`X86 Lower Tile Copy`<br>`X86 Return Thunks`<br>`X86 Speculative Execution Side Effect Suppression`<br>`X86 Suppress APX features for relocation`<br>`X86 speculative load hardening` | — |
| Lindwurm register clearing | — | `x86.zero_call_used_regs.x86_zero_call_used_registers` |

## Running the comparison

Build the dist binary in advance. Put the retargeted inputs in a separate
directory with unique stems. For the work configuration set the CPU and
tuning attributes to haswell and znver4 respectively and remove explicit
target features. Both tools read these attributes directly. On Linux with
permission for user-space performance counters, set `LLVM_BIN` to the
pinned LLVM bin directory and `PERF` to the perf executable.

```sh
nix develop -c cargo build --profile dist --bin cg_test
nix develop -c python3 scripts/compare_pass_costs.py prepare "$OUT" "$IN"/*.ll --llvm "$LLVM_BIN"
nix develop -c python3 scripts/compare_pass_costs.py run "$OUT" "$IN"/*.ll --llvm "$LLVM_BIN" --perf "$PERF" --cpu 7
nix develop -c python3 scripts/compare_pass_costs.py report "$OUT"
```

Preparation checks the LLVM pipeline against the table. It counts defined
functions and IR instructions with opt's function properties analysis.
MIR counts are operation lines after `finalize-isel` and
`x86_select_instructions`, respectively. They include pseudo instructions
and Lindwurm state operations. They need not correspond one for one.

Use an idle physical core and keep its sibling idle. The run sends assembly
to /dev/null. For each input it warms up all five configurations once,
then rotates their order for five rounds. Use `--warmups 0 --rounds 1`
in a separate output directory for a dry run. The final report is also
regenerable from the logs with the report command. Each group is summed
within a run before taking its median. Residual includes the difference
between the sum of medians and the median total. The summary sums input
medians, so longer inputs have greater weight. Individual pass medians
in `details.tsv` include nested rows for inspection only. The selection
and frame parent entries there already exclude the separately listed
scheduling and stack coloring times.
