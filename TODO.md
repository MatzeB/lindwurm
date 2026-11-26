# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

At the pin: every `.mi` test with a RUN line passes `target/debug/cg_test --check`; the whole-pipeline
assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on all compared test inputs (703; 17
skipped, mostly inputs Python or real LLVM rejects); corpus samples of seeds 2026-2098 are exact, with debug
verification on, except the one difference below. Two very large files (`cc635f5e`, `19047861`) take longer than the
comparison's 300 s in the debug build; their release assembly is unaffected by the recent changes.

The `--dwarf-dump` tests need GNU as or `llvm-mc` (AGENTS.md).

## Known assembly differences

- `e68c8b92` (seed 2077), `SIM4`: strength reduction keeps two induction variables with equal starts
  (`lsr.iv4`, `lsr.iv5`, an extra `sub 0, umin`) where Python keeps one; from there on the blocks and
  stack slots differ. Not looked into further yet.
- `737469f3` (seed 2089), `align_path`: strength reduction; Python expands more `smax`/`smin` bounds and two
  more address computations (`scevgep26`, `scevgep29`) than Rust. Not looked into further yet.

## Differences in the MIR dumps

The assembly is exact, but the MIR printed after a stage (e.g. `--stop-after=x86.isel.lower_generic.lower_x86_mir`)
still differs from Python's on about half of a corpus sample, all of it text that reaches no code:

- the data block: Rust prints `memory(target_mem0: .., target_mem1: ..)` where Python prints
  `memory(target_mem: ..)`;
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

- [ ] The debug metadata schema at LLVM 23 (`scripts/generate_llvm_debug_schema.py`): it is generated from
  an LLVM checkout of March 2024 and takes three later fields that clang 23 writes on top
  (`EXTRA_FIELDS`: `keyInstructions`, `atomGroup`, `atomRank`). LLVM 23 has four more node kinds
  (`DISubrangeType`, `DIFixedPointType`, ...) and field types the generator does not read
  (`MDUnsignedOrMDField`, `DwarfEnumKindField`, `DwarfLangDialectField`, `DwarfSourceLangNameField`,
  `FixedPointKindField`).
- [ ] The debug tools of the Python side that no Rust test needs: `scripts/dwarf_compare.py` (llc and
  llvm-dwarfdump comparisons), and the reader's decompression of `SHF_COMPRESSED` sections (zlib, zstd;
  `--dwarf-dump` asks GNU as for uncompressed ones).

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
