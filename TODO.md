# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

All 1,023 `.mi` tests with a RUN line pass `target/debug/cg_test --check` at the pin.
The whole-pipeline assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on
1,134 test inputs. It skipped 16 inputs that Python failed to compile. With Clang's forwarded backend switches
(`--extra-args="-x86-asm-syntax=intel -addrsig -stack-size-section -function-sections -data-sections -separate-named-sections
-nozero-initialized-in-bss -use-ctors -align-loops=64"`, and with `-unique-section-names=false` added) 991
of 995 each were exact when last compared, at an earlier pin; the 4 more skipped are Mach-O inputs, which these switches refuse.

With default debug verification, seeds 7302, 7303 and 7304 each match on all 100 files
(299 distinct files from the local corpus of 14,476), as do all 50 files of seed 7305
with `--extra-args="--relocation-model=static"`.
The whole corpus (14,935 files, slices 0-14 of `--sample 1000 --seed 1`) was last compared
at Python `1f4ac4ee` and is exact there, and the 5763 AVX and AVX-512 files with vector types at `9e0d6b7c`;
the files over the time limit were compared with `--python-timeout 3600`.

The release compiler builds all 14,476 local corpus files with both default and static relocation.
Retargeting to Haswell tuned for znver4 builds 14,464 and rejects 12 for missing AES or AVX-512F.
Diagnostics and exit status match `0890eb4bb` in all 43,428 comparisons. The two pins
change the following numbers of assemblies. Each pin column compares with its parent.
The net column compares with `0890eb4bb`. Every net change includes instruction changes.

| Mode | `ab3192bc7` | `ae3efabfc` | Net | Net with `!prof` | Random sample | Sample with `!prof` | Extra with `!prof` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Haswell tuned for znver4 | 2,710 | 3,171 | 3,070 | 2,232 | 1,000 | 732 | 0 |
| Default | 2,701 | 3,179 | 3,073 | 2,230 | 100 | 66 | 34 |
| Static | 2,548 | 3,077 | 2,962 | 2,156 | 100 | 75 | 25 |

For each mode we shuffled the sorted list of net changes with Python's `random.Random`
(seeds 70001, 70002 and 70003 in table order), took the sample and added files with
`!prof` in shuffle order to cover at least 100 such files. Every sampled and extra
file passed Python's `--check-regalloc` value-flow check and matched the Rust release
assembly byte for byte. None reached the 300-second Python timeout. On three sample
files per mode Python's assembly also matched with the checker off.

At `0890eb4bb` and `ae3efabfc`, Rust's `--check-regalloc` checked liveness and pressure. It passed
on all 3,475 retargeted files changed by either pin, including 405 where the second
pin restored the original assembly.

Rust now checks [allocated value flow](doc/regalloc_check.md) too. The release
compiler matched `7604b19f8` with the option off and on in all 43,428
comparisons, including diagnostics and exit status. The 1,259 Python checks
above all matched, including assembly. See the [costs](doc/benchmark_log.md).
The binary ran the checker twice for each of 451 functions in 12 sampled files.
On 373 single mutations across 92 functions, Rust and Python agreed on every
diagnostic and trace. Both reported 359 mutations. The other 14 swapped
commutable operands (13) or two copies of the same zero (1). Both also
reported the same wrong comparison operand in a separate 8,407-block function.

All 154 `.mi` and 292 `.t` files using `--check-regalloc` had their compiler inputs
checked. For the four `--serial-state` cases, Rust started at allocation on
Python's serial MIR and matched Python's assembly. Python also supplied the
captured MIR for the inline assembly round trip.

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
  expression (`test/x86/memory/store_runs_check.ll`), and an `addrspacecast` of an `addrspacecast` back to
  the original space to its operand (`test/x86/emit/cg_profile.ll`);
- a naked function's assembly, which Python writes between the functions of a dump after selection
  (`test/x86/emit/naked.ll`, `intel_inline_asm.ll`) and Rust leaves out;
- a module without functions stopped after a pass: Python writes nothing, Rust the target lines.

`--rewrite-statistics` agrees with Python's but for one rule only Rust has, `retag_thread_local`:
constant expressions are expanded from their text, which does not say that a global is
thread-local, so the rule renames such a `g.global` to `g.thread_local`, which Python's
`build_constant` makes directly.

## Not ported yet

- [ ] Inputs LLVM rejects that Python compiles (TODO_PYTHON.md, "Test inputs real LLVM rejects"),
  among them `allocsize` of a parameter that does not exist: Rust fails to parse them, Python
  compiles them.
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

These candidates from the nine-input profile at `adb7561d3` are still open.
Times are inclusive and overlap. The ranks refer to that profile.

* 4. Share immutable rewrite rule chains across functions (109 ms in
  `rewrites_of`). Preserve rule order, overlap errors, statistics and limits.
  Keep closures and caches that depend on the function separate.
* 5. Of 16.39 million `data_inputs` queries (197 ms), let read-only callers
  iterate in operand order. Keep snapshots across mutations.
* 6. Reuse borrowed vector shape information in `vector_ymm::cost` and
  `vector_legalize::rejects` (195 ms in vector-stage type lookups). A value ID
  alone cannot identify a type across rewrites.
* 7. Avoid constructing one lane and masking an already normalized scalar in
  splat queries (128 ms, 2.11 million `int_lanes` calls). Check poison, undef,
  negative integers, i1 and wide integers.
* 10. Share immutable callee attribute pairs during transfer (70 ms, including
  43 ms on the reader). Keep call and group attributes in order and invalidate
  on edits.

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
