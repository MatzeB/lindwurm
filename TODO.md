# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

At the pin: every `.mi` test with a RUN line passes `target/debug/cg_test --check`; the whole-pipeline
assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on all compared test inputs (679; 15
skipped, mostly inputs Python or real LLVM rejects); corpus samples of seeds 2026-2056 (1550 files) are exact except
`96b7b121`, `1ac85062` and `41e75c67` (see below) and three files where Python's MIR fails the debug verifier (`1c37f379`, `8c1b7556`, `17c38a52`; see
TODO_PYTHON.md), whose assembly is exact with `LLPARSE_VERIFY=0`.

One deliberate difference after `isel.llvm2mir.llvm2mir`: Python's data block drops the declarations of globals it
named `__unnamed_N` (`referenced_globals` looks them up by their parse-time name), which leaves its MIR referring to
undeclared symbols; Rust keeps them (`test/llvm_parse/function_headers.ll`).

## Known assembly differences

- [ ] Strength reduction orders a sum's terms differently from Python in corpus file `96b7b121` (gcc's
  `varasm.c`, `assemble_string`, seed 2041): Python's plan has `-1 * %a + (zext (smin ..)) + %b`, Rust's
  `-1 * %a + %b + (zext (smin ..))`, so `%lsr.add` adds its operands the other way round. The term ranks
  (`LoopRecurrences.rank`, shared by the loops of the function) first part when the inner loop's warm-up for
  the exit compare describes `%9 = zext %8`: Python takes `_compute_extended`'s invariant path and ranks the
  new `Extended(smin ..)` term there, before `ptrtoint %5` ranks `%5`; Rust ranks `%5` first and the
  extended term after it. Python is deterministic here (not the block-set order of TODO_PYTHON.md).
  Reproduce with `RANK` prints in `rank()` on both sides and
  `cg_test --stop-after=x86.strength_reduction.x86_strength_reduce --function=assemble_string`.

- [ ] Two more strength-reduction differences, found at pin bd3f4017 and not caused by the commits since
  the last pin (none touches strength reduction): `1ac85062` (seed 2052, `wipe_doColorXForm`), where
  Rust expands a recurrence (`lsr.mul`, `lsr.udiv`, an `i61` truncation) that Python does not, and
  `41e75c67` (seed 2056, `smpUMHEXBipredIntegerPelBlockMotionSearch`). Both differ from
  `isel.llvm2mir.llvm2mir` on, in `lsr.*` values; for the recurrence rewrite to check.

## Differences in the MIR dumps

The assembly is exact, but the MIR printed after a stage (e.g. `--stop-after=x86.isel.lower_generic.lower_x86_mir`)
still differs from Python's on about half of a corpus sample, all of it text that reaches no code:

- the data block: Rust keeps global metadata attachments (`!guid !N`) and prints `memory(target_mem0: ..,
  target_mem1: ..)` where Python prints `memory(target_mem: ..)`;
- builtin calls print `callee_argument_attributes` that Python leaves out, and some calls differ in an argument's
  attribute list;
- a few value names (`%.pn`) that Python numbers;
- the LLVM parser folds `getelementptr (i8, ptr @g, i64 0)` to `@g`, as LLVM does, where Python keeps the
  expression (`test/x86/memory/store_runs_check.ll`).

## Not ported yet

- [ ] The property checks of the generic MIR verifier, `isel/generic_verify.py`
  (`check_generic_properties`: per-opcode attributes, atomic accesses, constants by their own opcodes).
- [ ] Machine-verifier checks of `mir/verify.py`: the frame-lowering properties (`FRAME_LAYOUTED`,
  `FRAME_LOWERED` and what they require), landing pads (`_check_landing_pad`, the landing-pad edges in
  `_check_control_flow`), `_check_register_definitions` and the dominance of register definitions
  (`_check_dominance`). Frame slots in addresses are checked by name only, jump tables by number only.
- [ ] Loop-tree verification from `graph/loops.py` (`verify_loop_tree`; Python's pipeline does not call it).
- [ ] The rest of LLVM's semantic checks in the LLVM IR verifier: structural types, sizedness, SSA/CFG and
  many per-opcode rules are checked, but not every instruction, constant, attribute placement and
  intrinsic rule.

## Future region support

Nested regions are representable in a shared context. These extensions are
future work, not needed by the flat MIR the pipeline uses:

- [ ] Define and implement region deletion and teardown of nested containers.
- [ ] Define capture and dominance rules for values from enclosing regions.
  Verification currently expects definitions within the region being checked.
- [ ] Add nested-region text syntax when a dialect needs it.

## Generated x86 tables as position-independent read-only data

`src/x86/gen_tables/instructions.rs` (18004 `InstructionInfo` records, 13495 shared `OperandSpec`s,
the property layouts) and `registers.rs` are plain `static` arrays, so they are read-only, never
lazily initialised. But every name, asm string and operand name is a `&'static str`, a pointer the
loader must rebase: on `cg_test` they land in `__DATA_CONST,__const` (2.2 MB, read-only only after
relocation) rather than `__TEXT,__const`. To make them pure read-only data with no startup fixups
and a smaller image: records hold `u32` offsets into one string blob (name, asm, operand names)
and indices into the pools; `Opcode::name()` and friends slice the blob. Records shrink from 40+
bytes to about 16 and `OperandSpec` from 40 to about 16. The `by_name` binary search then compares
blob slices. Measure startup (`cg_test` on an empty module) and image size before and after; do it
only if it shows. The generator (`scripts/generate_x86_tables.py`) is the only place to change.

## Performance

- [ ] **Operation insertion in large blocks.** `Context::insert_before` / `move_operation` find a
  position by a linear search and shift the block's operation `Vec`, so a block of thousands of
  operations makes each rematerialization, reload or copy the allocator inserts cost O(block).
  `test/x86/arith/andn_tests_check.ll` (9,940 lines) spends 388 ms of the allocator's 1.4 s over
  the corpus there (`restore_value` -> `rematerialize`; 17 of 33 samples), and `fold_reload` another
  8. Python has the same shape (`list.index` + `list.insert`). Options: scan backwards from the
  last insertion point, remember the position of the anchor, or a linked-list / chunked block.
  Worth profiling again once the whole pipeline runs end to end.

## MIR tests (`test/**/*.mi`)

Every `.mi` test with a RUN line passes `cg_test --check`. `arith/wide_atomic.mi` and `odd_wide_atomic.mi`
have no RUN line: they are inputs of the prysk tests `cg.wide_integers.t`, `cg.wide_memory.t`, which Rust
does not run (Rust's error text has a `cg_test:` prefix where Python prints `ValueError:`).

Design note: the policy overrides of a run live in a thread-local (`policy::set_active_overrides`)
because several stages build their policy from the module; passing them explicitly would be cleaner.
