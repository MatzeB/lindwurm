# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

At the pin: every `.mi` test with a RUN line passes `target/debug/cg_test --check`; the whole-pipeline
assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on all compared test inputs (727; 17
skipped, mostly inputs Python or real LLVM rejects); corpus samples of seeds 2026-2033 at the current pin (and
2026-2039 at `494be0d1`) are exact with debug verification on. At Python `b7d90f61`, before the strength-reduction poison guards, the whole corpus (14,935
files, slices 0-14 of `--sample 1000 --seed 1`) was exact, but for 6 files Python fails on and 3 that take
longer than the comparison's 300 s in the debug build (`746ce991`, `51e26aec` and a third in slice 8; very
large files such as `cc635f5e` and `19047861`).

The `--dwarf-dump` tests need GNU as or `llvm-mc` (AGENTS.md).

## Known assembly differences

None at the pin.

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

## Python refactorings not mirrored yet

Python commits that change no output but restructure code Rust has a counterpart for (AGENTS.md,
"Porting Python commits").

- [ ] The generic builder API (`isel/generic_build.py`, `isel/rewrite_utils.py`; 7225ff3c, f95c6401,
  b4a272d8, 5419df66, bf634269, c6fc1a34, 1d7f0e21, 1a0d1fcb, 93a449b8, 237fcb7c, fe62a4b3,
  89236f4f, ba3b0abe and more): block-taking `build`/`build_value`/`build_values` with SSA operands,
  typed property records, explicit state and the `build_iconst`-style constant builders, in place of
  `src/isel/rewrite/builder.rs`'s anchored `Emit` chain with `Arg` and `Fields`; the forwarding
  builders inlined.
- [ ] `GenericRewritePolicy`, `rewrite_generic_mir()` and `x86_rewrite_policy()` (7b11345d) in place
  of `GenericExtra`.
- [ ] The scalar legalization split: a `ScalarLegalizationPolicy` in `isel/legalize` and the x86 part
  (`EXTENDING_LOAD_FORMS`, carrier widths, the pool rule) in an `x86/legalize`.
- [ ] llvm2mir's constants through the shared constant builder (9085c56e).
- [ ] Rewrite statistics, limits and the contract check (160c0020): rule names, `--rewrite-statistics`,
  `--rewrite-limit`, `--check-rewrites`.
- [ ] The options `--[no-]llvm-intrinsic-attributes` (Python's own attribute table written over the
  declarations, function attributes only), the transfer-state switches (`--serial-state`,
  `--[no-]constant-load-state`, `--[no-]pure-call-state`, `--[no-]safe-div-state`,
  `--[no-]fixed-alloca-state`, `--[no-]transparent-intrinsics`, `--[no-]parallel-read-calls`),
  `--register-pressure`, `--regalloc-cost`/`--emit-cost` (needs `x86/cost.py`) and `--check-regalloc`.
- [ ] `src/llvm_transform/linked_lcssa.rs` keeps LCSSA reconstruction behind several exits, which
  Python tried and reverted (44cb92bb, 108e3a41); only tests use it.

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
