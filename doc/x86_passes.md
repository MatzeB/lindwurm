# The x86 passes after selection

After `x86_select_instructions` the pipeline runs the passes below, in the order of Python's
`x86/passes.py`. A pass is checked against Python in two ways: on its own, running it on Python's
output of the previous pass (`--from-stage`), and as part of the whole pipeline.

```
python3 scripts/llvm2mir_compare.py WORKDIR --stop-after=STAGE --from-stage=PREVIOUS --per-function
python3 scripts/llvm2mir_compare.py WORKDIR --stop-after=STAGE --per-function
```

`--extra-args="--scheduler=current"` passes options to both implementations. Both runs print a
count per file and per function; a pass is right when every function is `exact`.

| Stage | Module | Notes |
| --- | --- | --- |
| `x86.combine.x86_combine` | `x86/combine.rs`, `x86/extension_analysis.rs` | three rounds per block |
| `x86.passes.x86_split_critical_edges` | `x86/passes.rs` | |
| `x86.passes.x86_duplicate_return_blocks` | `x86/passes.rs` | limit from `early_tail_duplication`; the frame-frequency threshold is not ported (0 copies regardless) |
| `x86.passes.x86_place_operations` | `x86/placement.rs`, `x86/fold.rs` | also folds constant and compared loads |
| `x86.cmov_conversion.x86_convert_cmovs` | `x86/cmov_conversion.rs` | `--no-cmov-conversion` |
| `x86.passes.x86_schedule` | `scheduler/`, `x86/schedule/` | normal scheduler, flag repair, macro-fusion adjacency, pressure scheduler (`--scheduler=current` stops before it) |
| `x86.setcc.widen_setcc` | `x86/setcc.rs` | the `SETCC32r` opcode is generated from the extras of the table generator |
| `x86.regalloc.x86_allocate_registers` | `regalloc/`, `x86/regalloc/` | the default allocator (`--regalloc current`); includes call exchange; `TRAP_KEEP` has its folded-slots property (`PropKind::TrapSlots`) |
| `x86.stack_ssa.x86_reconstruct_stack_contents` | `x86/stack_ssa.rs` | contents SSA for private stack slots; `finalize_frame_names` follows the printer's reach order for contents types |
| `scheduler.edge_moves.hoist_edge_moves` | `scheduler/edge_moves.rs` | |
| `x86.frame.x86_layout_frame` | `x86/frame.rs`, `x86/callee_saves.rs`, `regalloc/{callee_saves,frame_layout,frame_placement,stack_coloring}.rs` | `--stack-coloring` / `--no-stack-coloring` (default on); includes stack interference and lifetime analysis |
| `x86.prologue_epilogue.x86_prologue_epilogue` | `x86/prologue_epilogue.rs` | frame setup and teardown, shrink-wrapping, symbolic frame addresses become offsets |
| `x86.late_combine.x86_late_combine` | `x86/late_combine.rs`, `regalloc/post_regalloc_liveness.rs`, `x86/flags_late.rs`, `x86/setcc.rs` (`fixup_setcc`) | calls `fixup_setcc` and `reuse_surviving_comparisons` first, as Python does |
| `x86.passes.x86_duplicate_return_blocks@2` | `scheduler/tail_duplication.rs`, `x86/passes.rs` | after allocation; Python's `--stop-after` does not accept the `@2` name, so it is checked with `--from-stage` and through the stage after it |
| `x86.vzeroupper.x86_insert_vzeroupper` | `x86/vzeroupper.rs` | |
| `scheduler.block_layout.layout_blocks` | `scheduler/block_layout.rs` | `loop_alignment` / `function_alignment` from the policy |
| `x86.passes.x86_duplicate_branch_tails` | `scheduler/tail_duplication.rs` | `--branch-tail-duplication=N`; conditional tails in loops, after layout |
| `x86.passes.x86_duplicate_jump_targets` | `scheduler/tail_duplication.rs` | `--tail-duplication=N` |
| `x86.passes.x86_duplicate_bare_returns` | `scheduler/tail_duplication.rs` | replaces taken jumps with a lone `ret` for size and profile-cold functions |
| `x86.false_dependencies.x86_break_false_dependencies` | `x86/false_dependencies.rs` | |
| `x86.evex.x86_use_evex_forms` | `x86/regalloc/evex.rs` | |
| `x86.emit.x86_emit_function` | `x86/emit/` (`function`, `fp80`, `unwind`, writer), `asm_emit/` (format, data, CFI, unwind solver, LSDA planning and emission, module tail) | assembly text; compared whole file with `llvm2mir_compare.py WORKDIR --asm`. `--asm=body` is parsed; MIR input still defaults to full, not Python's `body` |

Known gaps: jump-table numbers are those of selection time (stale if layout reorders two or more table blocks; not hit by the corpus); COFF is rejected as in Python; `X87_CALL__*` result specs are patched in the emitter.

## Shared pieces

* `x86/access.rs`: operand, owner and block queries every pass needs.
* `x86/policy.rs`: `X86Policy` from a function's attributes, `PolicyOverrides` from the command
  line (`--no-cmov-conversion`, `--early-tail-duplication`, `--scheduler`), and the frame-pointer
  decision (`decide_frame_pointer`).
* `scripts/generate_x86_tables.py folds`: the load/compare unfolding tables, the subtraction to
  comparison table and the operand commutations, from `x86/instruction_lists.py` and
  `x86/mutate.py`.
* Machine instructions carry the `NO_CODE` trait of their table entry, as the cost models read it.

## Timing

`LLPARSE_TIMING=1` prints the time per stage (`doc/rust_build.md`).

## Analysis output (`--print-analysis`)

Python's `cg_test.py --print-analysis=NAME[,NAME]` prints what analyses say about the MIR as
`    // name: line` comments under a block's label or after an operation (`mir/notes.py`), so a
`.mi` test checks them like the rest of the output. Rust has the same mechanism
(`mir/notes.rs`; the driver's `ANALYSES`, the target-neutral `regalloc/analyses.rs` and its
x86 bindings `x86/regalloc_analyses.rs`, as Python's `regalloc/analyses.py` and
`x86/regalloc_analyses.py`). The register allocator's analyses are named
`regalloc.liveness` (live-in/out per block, in the order liveness found them) and
`regalloc.pressure` (GPR/XMM demand at each instruction), `regalloc.loops` (loop depth, header, block frequency), `regalloc.flow` (the allocator's lookahead for each argument and register result) and `regalloc.state` (the registers of arguments and of the values live at block boundaries, on allocated MIR).

```
python3 scripts/llvm2mir_compare.py WORKDIR --stop-after= \
    --from-stage=x86.setcc.widen_setcc --extra-args="--print-analysis=regalloc.liveness,regalloc.pressure" --per-function
```

Small fixtures: `tests/fixtures/mir_passes/analyses/` (`mir_passes.rs`).

## Register allocation

`src/x86/regalloc/mod.rs` supplies the x86 hooks. In `src/regalloc/`, `driver.rs` runs
`allocate_registers` and the block walk from Python's `regalloc/regalloc.py`.
The walk requires scheduled MIR with critical edges split and unspillable
lifetimes repaired. All blocks except the exit must be reachable.

The other phases use the same module names as Python. They share the
per-function records in `context.rs`. Once the flow summaries are available,
`costs.rs` prepares loop costs and `calls.rs` prices reloads across calls.
For each block, `entry.rs` picks incoming locations. Then `operation.rs`
allocates each instruction using the register operations in `state.rs` and
the preservation decisions in `calls.rs`.

Once the walk has recorded entry and exit states, `reconcile.rs` places
transfers on edges. With all spill points known, `deferred_spills.rs`
chooses where to store evicted values. The passes in `post.rs` coalesce
slots before the walk, remove unused register obligations before
reconciliation and simplify boundary parameters and fold reloads and
constants after spill placement.

The allocator and the pressure notes use the same backwards walk. Each bank starts
with its live-out values. Removing results gives the values that cross an instruction.
Their count and membership determine its pressure together with its register constraints.
Adding operands prepares the next step, even for an unscheduled operation. Equal peaks
keep the earliest scheduled instruction. After carrying loop invariants, only edited
blocks and blocks with different live-out membership need another pressure walk.

After operand classes are constrained, allocation owns one liveness snapshot for
pressure, invariant selection and flow. Carrying can change discovery order, which
breaks ties in allocation. If carrying edits MIR, allocation rebuilds the snapshot
once. With `--check-regalloc` or `--verify-each`, it checks the ordered live-ins and
live-outs and every loop block's pressure peaks against a fresh computation.
Only [`--check-regalloc`](regalloc_check.md) also snapshots register reads and checks
their values after allocation and after hoisting edge moves.
Later edge splits update the private liveness snapshot. The MIR verifier computes its own.

When collecting register clobbers, allocation also records which blocks contain
calls. Each loop combines the flags and clobbers of its own blocks and its children
in postorder. A join can then ask whether a loop calls without scanning the loop
or inferring calls from register clobbers.

When a header argument moves to memory, allocation indexes its pending back-edge
transfers by spill-slot leader. A join needs the transfers for one slot in loops
that contain the join. For each source it adds edge weights in the order edges
first acquired pending transfers across all slots. An earlier argument may have
skipped an arbitrary input, so the order for one slot alone can give a different
floating-point sum.
