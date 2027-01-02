# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

All 1,078 x86 and generic `.mi` tests with a RUN line pass `target/debug/cg_test --check`.
The whole-pipeline assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on
1,169 test inputs. It skipped 17 inputs that Python failed to compile. With Clang's forwarded backend switches
(`--extra-args="-x86-asm-syntax=intel -addrsig -stack-size-section -function-sections -data-sections -separate-named-sections
-nozero-initialized-in-bss -use-ctors -align-loops=64"`, and with `-unique-section-names=false` added) 991
of 995 each were exact when last compared, at an earlier pin; the 4 more skipped are Mach-O inputs, which these switches refuse.

With default debug verification, seeds 11401, 11402 and 11403 each match on all 100 files
(299 distinct files from the local corpus of 14,476), as do all 50 files of seed 11404
with `--extra-args="--relocation-model=static"`.
The whole corpus (14,935 files, slices 0-14 of `--sample 1000 --seed 1`) was last compared
at Python `1f4ac4ee` and is exact there, and the 5763 AVX and AVX-512 files with vector types at `9e0d6b7c`;
the files over the time limit were compared with `--python-timeout 3600`.

The release compiler builds all 14,476 local corpus files with both default and static relocation.
Retargeting to Haswell tuned for znver4 builds 14,464 and rejects 12 for missing AES or AVX-512F.
The allocation checker accepted every file that the last pins with changes in the corpus changed (`7730cf3e2`),
and every distinct function change, compiled once in one of the Haswell, default and znver4 modes, matched Python. See the [benchmark log](doc/benchmark_log.md) for the counts.

The `--dwarf-dump` tests need GNU as or `llvm-mc` (AGENTS.md).

## Known assembly differences

Rust still refuses AArch64 input with its existing unsupported-target diagnostic. Python now compiles it. No known assembly differences for x86.

## Differences in the MIR dumps

The assembly is exact, but the MIR printed after a stage (e.g. `--stop-after=x86.isel.lower_generic.lower_x86_mir`)
still differs from Python's on about half of a corpus sample, all of it text that reaches no code:

- the data block: Rust prints `memory(target_mem0: .., target_mem1: ..)` where Python prints
  `memory(target_mem: ..)`;
- builtin calls print `callee_argument_attributes` that Python leaves out, and some calls differ in an argument's
  attribute list;
- a few value names (`%.pn`) that Python numbers;
- the LLVM parser folds `getelementptr (i8, ptr @g, i64 0)` to `@g`, as LLVM does, where Python keeps the
  expression (`test/x86/memory/store_runs_check.ll`), and an `addrspacecast` of an `addrspacecast` back to
  the original space to its operand (`test/x86/emit/cg_profile.ll`);
- a module without functions stopped after a pass: Python writes nothing, Rust the target lines.

`--rewrite-statistics` agrees with Python's but for one rule only Rust has, `retag_thread_local`:
constant expressions are expanded from their text, which does not say that a global is
thread-local, so the rule renames such a `g.global` to `g.thread_local`, which Python's
`build_constant` makes directly.

## Not ported yet

- [ ] `split_after` (`isel/rewrite/split_block.rs`) moves the outgoing edges and successor
  probabilities to the new block but not the block's jump table, which Python's `split_after`
  moves too (`isel/split_block.py`). No rule splits a block that has one yet, so no output
  differs.
- [ ] The property checks of the generic MIR verifier, `isel/generic_verify.py`
  (`check_generic_properties`: per-opcode attributes, atomic accesses, constants by their own opcodes).
- [ ] Machine-verifier checks of `mir/verify.py`: the frame-lowering properties (`FRAME_LAYOUTED`,
  `FRAME_LOWERED` and what they require), landing pads (`_check_landing_pad`, the landing-pad edges in
  `_check_control_flow`), `_check_register_definitions` and the dominance of register definitions
  (`_check_dominance`). Frame slots in addresses are checked by name only, jump tables by number only.
  The register lifetimes of `mir/verify_registers.py` (`check_register_lifetimes`: overlaps, clobbers
  and early clobbers) are ported, in `mir/verify_registers.rs`.
- [ ] Loop-tree verification from `graph/loops.py` (`verify_loop_tree`; Python's pipeline does not call it).
- [ ] The rest of LLVM's semantic checks in the LLVM IR verifier: structural types, sizedness, SSA/CFG and
  many per-opcode rules are checked, but not every instruction, constant, attribute placement and
  intrinsic rule.

- [ ] The debug metadata schema at LLVM 23 (`scripts/generate_llvm_debug_schema.py`): it is generated from
  an LLVM checkout of March 2024 and takes the later fields and symbols that clang 23 writes on top
  (`EXTRA_FIELDS`, `EXTRA_SYMBOLS`). LLVM 23 has four more node kinds
  (`DISubrangeType`, `DIFixedPointType`, ...) and field types the generator does not read
  (`MDUnsignedOrMDField`, `DwarfLangDialectField`, `DwarfSourceLangNameField`,
  `FixedPointKindField`).
- [ ] The debug tools of the Python side that no Rust test needs: `scripts/dwarf_compare.py` (llc and
  llvm-dwarfdump comparisons), and the reader's decompression of `SHF_COMPRESSED` sections (zlib, zstd;
  `--dwarf-dump` asks GNU as for uncompressed ones).

## Python refactorings not mirrored yet

Python commits that change no output but restructure code Rust has a counterpart for (AGENTS.md,
"Porting Python commits").

- [ ] The options `--[no-]llvm-intrinsic-attributes` (Python's own attribute table written over the
  declarations, function attributes only), the transfer-state switches (`--serial-state`,
  `--[no-]constant-load-state`, `--[no-]pure-call-state`, `--[no-]safe-div-state`,
  `--[no-]fixed-alloca-state`, `--[no-]transparent-intrinsics`, `--[no-]parallel-read-calls`),
  `--register-pressure` and `--regalloc-cost`/`--emit-cost` (needs `x86/cost.py`).

## Shared target interfaces and AArch64

The Python backend now compiles AArch64. These shared interfaces and
moves are still open in Rust. Paths under `src/` give the Rust counterparts.

- `8c5b09198`, `b8e75d2d2`, `bfac93ace`, `6a3b562f4` separate the common pass driver, pipeline, stages and copy inventory from x86 driver options and debug target selection. Split `src/driver.rs` and the binaries along those lines, and connect `src/mir/targets.rs` and `src/debuginfo`.
- Step 4 needs target hooks for the x86 imports in `src/regalloc`, `src/scheduler` and `src/asm_emit`.
  These cover register classes and units, instruction tables and target rewrites, spill and copy
  recognition, unwind registers, invoke detection and constant-pool pruning. Use arrays padded to the maximum over
  targets, with each target's own counts for iteration and validation. Check IDs against those
  counts in debug builds and the verifier, and count register-unit limbs for both targets.
  Three mixed modules stay in `src/x86` until the hooks exist. `false_dependencies.rs` chooses
  sources and inserts x86 zeroing instructions, `loop_order.rs` reads x86 memory traits and
  fusion rules, and `stack_ssa.rs` decodes stack addresses and trap reads.
- Separate frame save decisions and lifetime events from x86 frame effects (`883e75bad`,
  `03ba1ceba`). Factor the PLT suffix choice out of the format (`b2610debd`).
- Expose the `use_signed_overflow` choice (`63608d381`, enabled on x86) and scalar shift
  expansion (`758f33ce1`) for other targets.
- `b7e4e7369` shares target feature application. Rust still uses x86 features in `src/x86/policy.rs`. The `allow_volatile` memory expansion switch of `02db2c317` stays off in `src/isel/lower_memops.rs`.
- `84de15d6d` binds the allocation and edge-move observers in `regalloc/check.py`. Rust retains the checks in `src/driver.rs` and `src/regalloc/check.rs`.
- `b7fea3153` adds the target choice `keep_long_recreations` to the allocator. It remains off in `src/regalloc/{calls,costs,context}.rs`.
- `7e0f9b2a3` adds `release_sparse_recipes`, `ccbeb6d1c` charges for rebuilding long recipes, and `589298572` allows a caller's home for a loop address. All three depend on target settings that stay off in `src/regalloc/{context,costs,flow,entry}.rs`.
- `8e294e01c` groups neighbours by `neighbour_key`. `796e32de6` defers carried indexed loads. See `src/scheduler/{adjacency,pressure,normal}.rs`. The target-specific use of `pressure_banks` also waits.

- `e4f559fd0` adds `skip_cold` to block tail copying (off on x86). The AArch64 pipeline
  also needs `rebuild_loop_invariants` (`0033ce905`) and `isel/carrier_extensions.py` (`d2a045313`, `0482b98d9`).
- `f5b66bed4` lets `isel/cse.py` share local selects (`local_selects`). See `src/isel/cse.rs`.
- `11dc62b25` orders readers of carried intermediates (`carried_intermediates`) in `scheduler/schedule.py`. See `src/scheduler/normal.rs`.
- `a64dbcf8a` needs `min_object_offset` on AArch64 loads and stores. Carry the
  lower bound from LLVM GEPs and memory instructions through generic MIR, aggregates,
  odd memory accesses and wide integers to memory disambiguation. Remove both entries
  from `DEFERRED_FIELDS` in `scripts/generate_generic_mir_tables.py` when porting the field.
- `ebaaaf114` lets a target load integer pieces of a constant-data copy (`immediate` in the memory
  policy, `LoadProperties.keep_constant`); x86 stores them all as immediates. Port both in
  `src/isel/lower_memops.rs` and `src/isel/simplify/load.rs`, and remove the entry from `DEFERRED_FIELDS`.
- `a4b209c50` writes the 32-bit signed quotient by a constant to W; with an X result a following
  zext reads wrong upper bits. When porting the division, run `test/aarch64/signed_division_word_asm.mi`
  and compare zext of sdiv and srem by constants with llc.
- `3f18137be` lets join arguments spare the registers later arguments arrive in (`spare_join_arrivals`,
  `_awaited_units()` in `regalloc/entry.py`, experiment `join-takes-arrivals`). It stays off on x86 and
  goes into `argument_register()` of `src/regalloc/entry.rs`.
- `fc3e6e665` gives `prefers_second()` estimated probabilities for blocks without their own; `src/mir/mod.rs` has it without them.
- `6c55a0ca0` and `4697bc925` add an optional `constant_cost` to `isel/store_merging.py` and `ir_transform/placement.py`. Only AArch64 passes it.
- `c646e1eaf` adds `CSEPolicy.keep_apart()` to `ir_transform/cse.py` and `placement.py`; only AArch64's policy answers yes. In Rust it belongs in `CsePolicy` and `PlacementCse` of `src/x86/placement.rs`.
- `640858f39` adds `light_join_constants` (`_light_constant_arrivals()` in `regalloc/entry.py`, experiment `join-constants-light`).
  It stays off on x86 and goes into `argument_register()` of `src/regalloc/entry.rs`.
- `23ffe7fe5` adds `side_exit_homes` (experiment `homes-side-exits`): joins get shared homes also where paths leave the region,
  of up to 256 blocks there (`c5e6b36a3`).
  It stays off on x86 and goes into `hammock_joins()` and `record_join_preferences()` of `src/regalloc/driver.rs`.
- `c43f957c2` lets blocks of one innermost loop share a tail that holds a call (`CommonTails.calls`, `frequencies`, `block_frequencies()` in `scheduler/block_merging.py`).
  It stays off on x86 and goes into `share_tails()` of `src/scheduler/block_merging.rs`.
- `caa0eabff` asks `aarch64_tail_obstacle()` before it copies a return for a tail call; x86 asks `shared_tail_obstacle()` in `src/isel/tail_calls.rs`.
- `980ede1a7` shares dynamic stack lowering. For AArch64 add the size_error override and explicit_state option in `src/isel/dynamic_stack.rs`.
- `857c1d82c` and `cdd902455` add `isel/raise_load_states.py` to move loads across disjoint stores for pairing. Port it alongside `src/isel/mir_state.rs` when adding the AArch64 pipeline.

- `d8bd8ddd3` uses `sink_definitions` for AArch64 TLS before selection.
  Add it with the AArch64 TLS rules and the placement hooks.
- `5576a60dc` and `76458cfaa` require AArch64 debug targets, ELF relocations
  and mapping symbols in the reader, and Darwin debug sections. Include
  `test/debuginfo/aarch64.ll` in the comparison when that target is available.
- `e4f8c3bb0` and `41236a2d9` need the `macho_sections` target syntax
  switch and `asm_emit/macho.py` for AArch64 sections, zero fill, cstrings
  and linker retention. The switch stays off for x86.

- `0220873c6` adds the Darwin stack protector policy and array classes. Wire
  the Darwin flag and protected object layout into AArch64 frame lowering.
  x86 leaves the flag off even on Mach-O.
- `865add993` lowers memset patterns on AArch64. Port it with the target.
- `d14b440e6` adds AArch64 sibling calls. Use the shared tail-call checks
  and pass the four division opcodes to edge hoisting (`24977ae9d`).

- `4ee0afd2c` made `--regalloc-experiment` common in Python's `x86/options.py`.
  Rust already accepts it on x86. Forward it to AArch64 when its allocator lands.
- `524564bf9` and `53f133a72` enable `order_call_inputs` only for AArch64.
  Port the ordering in `regalloc/operation.rs` and the `until_read` option of
  `_try_preserve` in `regalloc/calls.rs`. Run the ABI fuzzer at `073708ca4` or
  later for narrow arguments with dirty upper bits and indirect tail calls.
- `25bf573b9` records the split arguments of variadic calls (`variadic_types`), `b0cce148f` hoists edge moves again
  after frame lowering. The table generator leaves the field out until AArch64 calls are ported.
- `ef07f1abe` adds the policy hook `memory_piece()` to `isel/vector_legalize.py`, with which NEON loads and stores the
  rest of a widened piece as integers of 8, 4 or 2 bytes. x86 answers None. Port it with the target.
- `d925121b8` passes a dialect to the MIR parser, printer, symbol lookup, verifier and register diagnostics. Rust spells x86 directly in `mir_parse`, `mir_print`, `isel` and `x86`.
- `56ade9816` adds the AArch64 operation alias to `ir/print.py`. Extend Rust's operation name formatting for the new dialect.
- `08f9df72d` puts generic MIR phases on pipeline stages. Rust uses `src/isel/phases.rs` and stage names in `src/driver.rs`.
- `2f657b6da` adds a common refusal base class. Rust already has `Raised::RefusedInput` and `DriverError::RefusedInput`.
- `cdf1039fd` groups x86 options. Rust still parses them in the driver and binaries.
- `376c8d75c` supplies a `Target` record with dialect, parse context, MIR completion and LLVM defaults. Rust checks the triple only.
- AArch64 support remains deferred for `dd83ddb9b` (QEMU), `9da591313` (policy), `5c6f5a025`, `e5112502e`, `6307309af` (integer operations and wide moves) and the AArch64 dialect of `56ade9816`.

The log update `2021e7ee3` and the Python checkout comparison and import
report (`da79ffa17`, `21798120a`) need no Rust port.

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

Measurements of finished work and rejected alternatives are in
[doc/benchmark_log.md](doc/benchmark_log.md).

### Instruction selection

- [ ] Borrow vector type answers without cloning in `vector_ymm::cost` and
  `vector_legalize::rejects`. Estimated saving on the nine inputs is 40–70 ms
  for medium effort. A value ID alone cannot identify a type across rewrites.
- [ ] The narrowing walk prices every vector component although only
  `BuiltinCall` operations use the result (about 45 ms on the nine in the first
  profile). Python first, because skipping the query delays the refusal of
  vectors of `ptr addrspace(1)`.

### Larger gaps without a small fix

- [ ] Measure the remaining boundary cleanup in `simplify_boundary_parameters`, including the cost of
  reconstructing parameters and applying deferred `replace_block_arguments` edits.
- [ ] In vector legalization, separate `component_policy` and `Legalizer::piece` from
  the constant GEP decoding already addressed.
- [ ] Reduce pressure state copies without changing candidate order. On `c3c4c4e3`
  after the scheduler pin, beam search accounted for 9.2% of sampled user cycles and
  `build_problem` for 0.7%. Changes to search width, pruning or allocation
  decisions need a Python change first.

### Tables still using the previous hash

`PreviousMap` and `PreviousSet` in `src/hash.rs` preserve the old Rust bucket order.
Before removing each exception, test the observable choice against Python.

- [ ] `mir_parse/parse.rs`, `FunctionState.blocks` — Python's `mir_parse/parse.py`
  checks blocks in order of first mention, including forward references. Report the
  first still undefined block at its first mention.
- [ ] `isel/rewrite/mod.rs`, `Rewrites.exact` — for a new prefix, Python's
  `Rewrites._check_overlap` in `isel/rewrite.py` checks exact names in registration
  order, then prefixes in registration order. The first clash determines the error.
- [ ] `llvm_ir/module.rs`, `Module.literal_constants` — Python's
  `llvm_ir/constant_pool.py` reuses the first literal interned for a key. It has no
  corresponding table rebuild. Rust's `llvm_ir/module/type_binding.rs` normalizes
  types and reinserts keys. Check which error comes first and which value survives
  when distinct keys become equal.
- [ ] `llvm_analysis/lsr_candidates.rs`, `CandidatePlan.chain_registers` — Python's
  `llvm_transform/strength_reduction.py` uses a set for membership only. It specifies
  no traversal order. Rust's `llvm_analysis/lsr_selection.rs::problem` validates the
  registers in set order. Check whether multiple failures can change the first error.

### Other performance work

- [ ] **Shifting the block's operation `Vec`.** Finding an operation's position is cheap now
  (`Context::operation_index`: a hint per operation and per block), but inserting or removing
  still shifts the rest of the block: a memmove per edit, O(block) in principle. Not visible in
  profiles so far (`andn_tests_check.ll`, 9,940 lines, the largest blocks seen).

## MIR tests (`test/**/*.mi`)

Every `.mi` test with a RUN line passes `cg_test --check`. `arith/wide_atomic.mi` and `odd_wide_atomic.mi`
have no RUN line: they are inputs of the prysk tests `cg.wide_integers.t`, `cg.wide_memory.t`, which Rust
does not run (Rust's error text has a `cg_test:` prefix where Python prints `ValueError:`).

Design note: the policy overrides of a run live in a thread-local (`policy::set_active_overrides`)
because several stages build their policy from the module; passing them explicitly would be cleaner.
