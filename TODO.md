# Remaining port work

## Python reference pin

The pinned revision is the submodule's (`git submodule status`); how the pin moves and what is checked is in
[AGENTS.md](AGENTS.md).

All 1,021 `.mi` tests with a RUN line pass `target/debug/cg_test --check` at the pin.
The whole-pipeline assembly comparison (`scripts/llvm2mir_compare.py WORKDIR --asm`) is exact on
1,134 test inputs. It skipped 16 inputs that Python failed to compile. With Clang's forwarded backend switches
(`--extra-args="-x86-asm-syntax=intel -addrsig -stack-size-section -function-sections -data-sections -separate-named-sections
-nozero-initialized-in-bss -use-ctors -align-loops=64"`, and with `-unique-section-names=false` added) 991
of 995 each were exact when last compared, at an earlier pin; the 4 more skipped are Mach-O inputs, which these switches refuse.

With the default debug verification levels, all 100 files of each of seeds 7282, 7283
and 7284 match exactly (300 distinct files from the local corpus of 14,476), as do all 50
files of seed 7285 with `--extra-args="--relocation-model=static"`. At `7a3af7f30`, the
old and new allocator lookahead agreed at every block entry, exit and suffix position
on seeds 7186–7188, 7189 static and seven Haswell inputs tuned for znver4 after
converting block positions to distances from the query. At `ca884c9d9`, seeds 7174–7176 and 7177 static also
matched with `LLPARSE_VERIFY_EACH=1`. All 1000 files of seed 7048 matched at `caf1b9e9`.
The whole corpus (14,935 files, slices 0-14 of `--sample 1000 --seed 1`) was last compared
at Python `1f4ac4ee` and is exact there, and the 5763 AVX and AVX-512 files with vector types at `9e0d6b7c`;
the files over the time limit were compared with `--python-timeout 3600`.

The release compiler builds all 14,476 local corpus files with both default and static relocation.
Retargeting to Haswell tuned for znver4 builds 14,464 and rejects 12 for missing AES or AVX-512F.
Assembly, diagnostics and exit status match `374e13d1a` in all 43,428 comparisons.
At `8ad592d45`, forcing `LLPARSE_VERIFY_EACH=1` on all 14,476 retargeted files also gave identical results.

With the first register code deciding the class, all 500 debug asm cases
(seed 7269) matched llc 23 without refusals. For `Qm` with RAX, RBX, RCX and RDX
clobbered, llc can fall back to memory while Python and Rust refuse the input.

With the Q and R constraints, all 1,000 debug asm cases (seed 7264) matched
llc 23 without refusals. The checker passed with all four combinations of
llc and Rust compiling the functions and their caller.

After removing private edge blocks, the allocator fuzzer matched llc 23 on
all 8,000 debug cases (seed 7256) and 1,000 dist cases (seed 7257) with Haswell
tuned for znver4. Neither side refused a case. Across the nine inputs with
static relocation, dist instructions fell by 2.43% in register allocation
and 0.62% overall relative to `ca0d23646`. The 15 small files used 0.24%
fewer instructions overall and the minimal function used 0.22% more.

At `431c6733c`, the allocator fuzzer (seed 7255, Haswell tuned for znver4)
matched llc 23 on all 4,000 debug cases and 1,000 dist cases
(1,000 and 250 per generator respectively). Neither side
refused a case. Checking the register returned by removal in release cost
0.006% in dist instructions across the nine inputs compared with checking
only in debug builds. The loop-header and live-out assertions run in debug.

Across nine Haswell inputs tuned for znver4 with static relocation, the four
selection changes through `ba29fb03e` reduced dist instructions in selection
by 3.48% and overall by 1.23% relative to `adb7561d3`. The lookahead change
at `e72aef107` reduced allocation instructions by a further 1.18% (ceval
3.33%, sqlite3 1.02%, reader 0.98%). Together they saved 1.52% overall
and 0.99% on the 15 small inputs. On the nine inputs and 350 samples from seeds 7246–7249,
the definition-order comparison matched all 40,480 walks, including order
within each block. The printed `regalloc.flow` matched before and after
the lookahead change. Moving and copying cursor hints cost about 0.05%
of total instructions, so the cursor API is unchanged.

The allocator changes through `f2b023c48` reduced dist user instructions by 2.72% over nine
Haswell inputs tuned for znver4 with static relocation, relative to `dd08fe145`. Allocation alone
used 7.95% fewer instructions (ceval 14.55%, sqlite3 8.00%, reader 4.35%). On those nine inputs
and the 350 corpus samples from seeds 7242–7245, a scratch build compared the pressure peaks and their
locations, ordered live-ins and live-outs, loop calls and clobbers, and spill-slot costs
against the old computations. All matched, including the bits of all 6,166 cost queries.

On the 4096-field reader with Haswell tuned for znver4 and static relocation, six
interleaved dist runs per version gave median peak RSS of 1,051 MiB at `5a94a563b`,
1,047 MiB after unwind and 1,010 MiB after lookahead. The two changes reduced
user instructions by 1.14% and a further 0.79% respectively. Lookahead alone
reduced instructions by 13.23% on ceval and 2.62% on sqlite3 (five pairs each).

The analysis manager and verification changes reduced dist user instructions by 0.48% on
the minimal function, 1.51% across the 15 small inputs and 1.68% on the 4096-field reader
with Haswell tuned for znver4. Release builds still run full verification after allocation.
At `f43f55f81`, keeping or discarding local SSA names gave identical results in all three modes. Compared with `866b0bc6c`, only the 25 files with block
addresses changed in each run. Only the `.LBA` labels changed, and all 75 assemblies match Python.

For sum trees, all 89 CPU entries in `FLOAT_PORTS` matched Python. All 22,320 generated
functions matched Python across Haswell tuned for znver4, default x86-64, znver4,
Skylake and Haswell. Assembly changed from `59b6d361f` for 8,630 of them, all with
`reassoc`. A separate loop that exceeded the recurrence walk limit before a second
chain also matched. Against llc 23, all 3,082,240 strict lane comparisons matched
bit for bit. Of 9,246,720 comparisons in total, 2,148,499 differed with reassociation
allowed. Both results stayed within the contraction tests' rounding bound.

For floating-point min/max, 21,120 generated functions matched Python across Haswell
tuned for znver4, default x86-64 and znver4. Of 34,897,920 output lanes compared
with llc 23, 30,951,998 matched bit for bit. Differences included 1,149,612 NaN
representations, 13,408 zero signs under LLVM issue 174730, 48,632 zero signs with
`nsz`, and 2,661,382 inputs excluded by `nnan` or `ninf`. In the other 72,888 lanes,
llc gave a numeric operand the wrong sign when the other operand was a NaN in
`minimumnum` or `maximumnum`. Rust and Python gave the number with its original sign.

The contraction pin changed the same 202 files in each run compared with `711423822`.
All 606 changed outputs matched Python exactly.

For the floating-point contraction and reduction pin, 5,184 generated functions matched
Python across Haswell tuned for znver4, default x86-64 and znver4. Against llc 23,
all 172,800 strict executions matched bit for bit. Of 331,776 executions in total,
31,170 differed with contraction or reassociation allowed. Both results were within
the rounding bound based on the operation count and absolute terms of a long double reference.

For the vector pins compared with `d904365c2`, assembly changed for 132 files on Haswell tuned for znver4 and
134 files each with default and static relocation. All 400 changed outputs match Python exactly.

The three loop pins changed no assembly in the generated reader either. Release results
from `3259d409f` to `4410b1d52` on the Haswell thrift reader, with the SHA-256 prefix of each output:

| Fields | Instructions (billions) | User seconds | Peak RSS (KiB) | SHA-256 |
| ---: | ---: | ---: | ---: | --- |
| 1,024 | 53.07 → 41.77 | 4.36 → 3.75 | 460,112 → 450,140 | `e3482709` |
| 2,048 | 154.95 → 102.67 | 12.96 → 9.15 | 1,068,372 → 850,404 | `b4f45de1` |
| 4,096 | 517.15 → 281.79 | 45.18 → 25.93 | 3,074,848 → 2,032,880 | `8d85bb77` |

At 4,096 fields the live heap peaks at 2,278 MB in LLVM-to-MIR conversion. Loop scopes in
branch probability estimation account for 1,609 MB in cached sets and vectors.

The shared branch probability index replaces those sets and vectors. With the switch,
boundary parameter, tail duplication and edge read changes, the dist build measured
the following on the same reader from `ab0554b20` to `dac47346e`. All three hashes stayed the same.

| Fields | Instructions (billions) | User seconds | Peak RSS (KiB) |
| ---: | ---: | ---: | ---: |
| 1,024 | 40.19 → 36.24 | 3.45 → 3.29 | 436,232 → 451,056 |
| 2,048 | 99.77 → 83.99 | 8.22 → 8.32 | 815,340 → 840,768 |
| 4,096 | 277.51 → 214.05 | 23.39 → 21.62 | 2,020,676 → 1,623,980 |

Stopping at the removed use and removing merged blocks in batches (`8987b9740` to
`9ba99ad2b`) preserved the reader assembly. Median dist instructions over five runs
fell from 84.01 to 75.32 billion at 2,048 fields and from 214.05 to 179.23 billion
at 4,096. The cycle counts varied widely under shared load. For 50 corpus files,
instructions fell 0.146% on Haswell tuned for znver4 and 0.126% with the original targets.

On the Haswell reader, LLVM 23.1.0 llc at `-O3` and both dist builds ran on CPU 7
with its SMT sibling idle (0% median activity, 0.139% maximum). Each size had one warmup per compiler followed by five
runs in alternating order, all writing assembly to /dev/null. Each cell gives the
median and the minimum–maximum range. Cycles are user cycles.

| Fields | Compiler | User s | Wall s | Cycles (billions) | Peak RSS (KiB) | Page faults |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 2,048 | llc 23 | 2.15 (2.15–2.17) | 2.21 (2.21–2.22) | 12.12 (12.07–12.12) | 270,524 (270,468–272,824) | 76,819 (76,813–76,823) |
| 2,048 | `8987b9740` | 7.02 (6.99–7.06) | 7.41 (7.40–7.46) | 39.76 (39.67–40.03) | 844,884 (837,648–852,456) | 542,011 (523,019–556,151) |
| 2,048 | `9ba99ad2b` | 6.82 (6.76–6.82) | 7.20 (7.17–7.21) | 38.56 (38.44–38.60) | 846,672 (837,400–852,472) | 535,033 (534,439–549,002) |
| 4,096 | llc 23 | 7.04 (6.97–7.06) | 7.18 (7.11–7.19) | 39.64 (39.27–39.68) | 468,032 (465,676–468,236) | 180,815 (174,542–181,162) |
| 4,096 | `8987b9740` | 17.81 (17.77–17.99) | 18.71 (18.70–18.88) | 100.92 (100.74–101.81) | 1,647,712 (1,643,376–1,652,964) | 1,237,420 (1,194,983–1,263,810) |
| 4,096 | `9ba99ad2b` | 16.96 (16.89–17.03) | 17.86 (17.81–17.92) | 96.22 (95.90–96.52) | 1,642,032 (1,623,756–1,658,104) | 1,211,780 (1,180,257–1,255,483) |

At `6c01664e7`, the generated math cases gave 8,576 exact assemblies and 2,064 shared
refusals across Haswell tuned for znver4, x86-64, znver4 and static Haswell. LLVM 23
crashed compiling 74 cases. The other 8,502 ran against llc. Differences included
NaN representations, signed zeros and vector frexp exponents. For the affected
frexp shapes all 3,536 Rust lane results matched libm.

After late expansion of x86_fp80 lanes, all 576 vector min/max functions matched
Python. In 124,704 comparisons with llc, only NaN representations and zero signs
under `nsz` differed. Both compilers still reject all 48 vector x86_fp80
`llvm.is.fpclass` cases in the matrix.

For the vector pins, all 5,120 generated shuffles and 10,240 address-vector comparisons matched
Python on Haswell tuned for znver4, x86-64, Haswell and znver4. All 798 shuffles run against
LLVM 23 agreed on the defined lanes. Two more bfloat shuffles crashed llc during compilation.

At `d904365c2`, with pseudo probes, all 1,882 assembly comparisons against Python were exact across Haswell
tuned for znver4, default and static, each with and without function sections. The sample used
300 C and C++ inputs plus 13 or 14 ThinLTO modules per configuration. All 1,881 MIR comparisons
at transfer, selection and layout had identical probe fields and descriptor payloads.
After the one-byte name fix, all 1,882 strict descriptor comparisons with LLVM 23 pass.

Sharing opcode masks, initializing names on demand and generating the SIMD rewrite lists
reduced the instructions for a minimal function from 22.60 M to 5.72 M in release and
from 19.29 M to 5.23 M in dist. An empty module still takes 2.18 M and 1.95 M respectively.
With Haswell tuned for znver4, dist instructions fell 36.0% over 15 small files and 0.20%
over the full 50-file sample.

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
  `--register-pressure`, `--regalloc-cost`/`--emit-cost` (needs `x86/cost.py`) and the rest of
  `--check-regalloc`. Rust checks ordered liveness and pressure peaks, but does not yet verify
  allocated value flow. Python's checker treats equal operations on sibling edges
  as one value and skips repeated work (`2408be5f7`, `c285fb3e4`).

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

On ceval with Haswell tuned for znver4 and static relocation, batching LSR checks
(`a61f68366`) reduced dist instructions by 14.06%. Median peak RSS in 11 more
alternating pairs rose from 333,300 to 344,288 KiB (+3.30%). The requested heap
peak was 261.845 MB in register allocation with either path in a single metered
build. The LSR peak stayed at 13.690 MB and allocations fell from 3,334,648 to
2,303,083. With jemalloc decay disabled for diagnosis, RSS fell from 386,136 to
379,104 KiB over four pairs. The evidence points to less time for decay before
the peak. Decay settings are unchanged. The reader had identical requested
peaks (844.367 MB) and allocation counts (157,957,022) on both paths.
With the sibling-demand filter (`52e97c860`), reader RSS rose 1.21% while
requested peaks stayed at 424.431 MB in placement and 844.367 MB overall.

The ranks below refer to the nine-input pass comparison after the pressure scheduler
change (`doc/pass_costs.md` describes the mapping). The counts refer to that build.

- [x] **1. LSR verification.** Check the function at entry and exit of each nonempty
  PHI-edge preparation call. Debug builds and explicit verification check each edit.
  Failed batches roll back and replay the checked edits in order.
- [x] **2. Placement CSE.** Use structural keys, comparing properties on a hash hit.
  An oracle compared the old and new equivalence classes on 1,288,507 keys across
  350 corpus runs and the nine inputs, including 4,867 operations with select hints.
- [x] **3. Allocation scans.** On the reader, `save_block` climbed 134,234,112
  loop parent links and `later_call_reloads` inspected 335,646,769 tuples for
  32,801 matches. Indexing outermost loops and reloads by block and value
  (`b7c35481d`) cut reader dist instructions by 2.49%, cycles by 2.29% and
  peak RSS by 0.51%. Requested peak heap fell from 844.367 to 838.075 MB on
  the reader and stayed at 261.845 MB on ceval. Old and new queries agreed
  on the nine inputs and 350 corpus runs, including 65,976 bit-identical
  local sums. The two nonlocal experiments also matched on 50 inputs each
  (10,714 and 8,928 sums).
- [x] **4. Placement pairs.** Of the reader's 8,394,768 pair attempts the
  sibling-demand filter skipped 8,386,064. The ordered trace of 62,050 accepted
  merges, including survivors and reoffers, matched on all nine inputs and
  350 corpus runs. Reader dist instructions fell 9.24% and cycles 6.97%.
- [x] **5. Pointer provenance.** On ceval, 12,296 `check_inalloca_users` walks
  in strength reduction checked 6,951,378 instructions. A module flag records
  even proposed `inalloca` markers (`3637f2ccb`). Debug builds check skipped
  walks. Ceval dist instructions fell 9.73% and cycles 9.29%.
- [x] **6. Boundary simplification.** On the reader 676,310 of 848,422 incoming
  maps had one key, 131,304 feed maps were empty and 430,293 had one key.
  Storing single entries inline (`d3d90b0e6`) preserved counts, last-use order
  and deferred replacements across all nine inputs and 350 corpus runs, with
  4,116 feed promotions during the reader worklist. Requested peaks stayed at
  838.075 MB on the reader and 261.845 MB on ceval. In 11 alternating dist
  pairs, reader median cycles fell from 65.887 to 64.681 billion (1.83%,
  faster in 9 pairs), peak RSS fell 5.86% and SQLite median cycles fell 0.39%.
  Separate profiles with `simplify_boundary_parameters` kept out of line
  estimated 6.10 to 4.80 billion cycles there on the reader and 490 to 404
  million on SQLite (means of two runs per build).
- [x] **7. Pressure analysis.** Checking `through` for duplicates took 247 of
  3,538 allocator samples on ceval. The liveness sets and scheduler bitsets
  already supply unique values (`9ee1df94a`). Debug builds check that premise.
  Ceval dist instructions fell 8.30% and cycles 5.61%.
- [ ] **8. Beam copies.** Two redundant copies accounted for 253 of 3,447
  search samples on `c3c4c4e3` (at most 21 ms). Compute the live area before
  moving the live list into the state and update the candidate's private watch
  copy in place. Check trial counts, budgets, ordering, cycles and peak RSS.

- [x] **Pressure scheduling.** `58ed3234e` shares liveness, skips blocks with
  one legal order and builds adjacency problems only for separated pairs. Search
  evaluates the baseline once and updates ready sets only for surviving states,
  preserving reverse trial order, exact ties and budgets. Dist user instructions
  fell 8.18% across the seven inputs and 5.00% across the 15 small inputs with
  Haswell tuned for znver4 and static relocation (sums of paired-run medians).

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

### Parsing and assembly

Five alternating dist pairs per input, Haswell tuned for znver4, static
relocation. Sums of nine file medians against `7cc8d1192` gave parsing
1181.5 to 1118.3 ms and emission 786.0 to 572.1 ms.
Total user instructions changed by -1.903% and cycles by -1.225%.

- [x] **3 and 7. Templates and operands.** `9546fdd94` reuses buffers for
  ordered substitutions and integers, and borrows register spellings.
- [x] **4. Scanner.** `a9a6a7b27` scans ASCII runs and records the word
  boundary while recognizing labels. Tokens, positions and errors matched
  on 1,580 inputs and 52,140 mutations and truncations.
- [x] **8. High-byte registers.** `cbf04add7` keeps up to four registers inline.
- [x] **2. Branch targets.** `9829b1708` reads the outgoing edges on demand.
  With all four changes the bytes emitted per operation matched the baseline
  for 2,025,363 operations in each of the AT&T and Intel syntax runs.

The next five-pair comparison against `0e1e8b792` used the same nine inputs.
Parsing took 1,049.5 ms against 1,118.3 ms. User instructions fell 0.79% and
cycles 0.44%. On 1,189 additional parser cases the output, first diagnostic,
location and exit status matched (1,105 refusals and 84 successes). Counts
below are from the [original timer comparison](doc/pass_costs.md).

- [x] **1. Attribute group users.** For 201 definitions the parser visited
  22,365,215 instruction slots to check 18,959 calls. `88c8a8a37` indexes
  users in global, function and call slot order. Native edits keep the full
  scan. `cf54f04a6` also handles extensions before the first reference.
- [x] **6. Instruction forms.** `cf54f04a6` reuses the checked form for one
  instruction during initial operand assignment and verification (originally
  4,112,045 queries). The first check stays at its original operand.
- [x] **9. Primitive types.** `ed9b60cc9` accepts the type table's 17 fixed
  handles directly. All others keep their structure and ownership checks.
- [x] **10. Swift error values.** `ca83768b3` tracks `swifterror` conservatively
  alongside `inalloca`. Calls and stores keep the full check even in its
  absence because the walk can report other errors there.
- [x] **5. Unwind rows.** `e3484892d` indexes reachable blocks in reverse
  postorder and fills one effect buffer after frame convergence. Saved
  locations in each row use a fixed array. Across the three corpus modes
  the two implementations agreed on 39,418,452 block entry states,
  98,033,895 rows (including unchanged ones) and 6,484,810 directives.
  Against `8633ce7f5`, five alternating dist pairs per input reduced total
  emission on the nine inputs from 571.9 to 511.2 ms, user instructions by
  0.37% and cycles by 0.75%. Requested heap peaks stayed at 838.075 MB on
  the reader and 261.845 MB on ceval.

### LLVM reader construction

At `342b4220b`, five alternating dist pairs per input against `9efba8f40`
(Haswell tuned for znver4, static) reduced the sum of the nine file medians
for parsing and shrinking from 1,232.7 to 1,055.7 ms. Whole-run instructions
fell 0.38%, cycles rose 0.64% on the shared machine.

- [x] `3131b4562` gives consecutive local numbers a dense table. Gaps and
  byte names still use the map. `2cad5e57a` classifies forward references by
  instruction position. Both position tests agreed with the old sets on
  3,362,705 operands, including 390,229 forward references.
- [x] `70278e17a` reuses a validated view of the input when available.
  Token spans and diagnostics matched on 2,689 originals and 88,737 variants.
- [x] `b0818e4eb` reads flag attributes directly after lookahead. The
  attribute results and cursor positions agreed at 869,515 reads.
- [x] `342b4220b` stores canonical 32-bit numeric operand slots directly and
  lists direct callees for inference. The ordered linking trace, use lists
  before and after explicit permutations and after upgrades, inferred
  signatures, printed modules and errors agreed on 6,423 inputs.

In 11 further pairs on CPU 7 with its sibling nearly idle, median paired
whole-run cycles fell 0.20% on ceval, 0.53% on 29fc463b and 0.59% on the
reader. On the reader, parsing saved 87.3 ms and later passes took 20.3 ms
more. The scheduling penalty fell from 41.8 to 2.8 million cycles when both
parsers ran in one binary with the same backend, consistent with code layout.

The reader's requested heap peak during parsing fell from 228.8 to 193.0 MB.
Both versions retained 86,520,456 bytes after shrinking and peaked at
838,076,233 bytes during register allocation in the counted build. Full-run
peak RSS rose by 14.7 MiB in the pinned pairs. With jemalloc decay disabled,
the difference fell to 0.52 MiB over five pairs, but absolute peaks
rose from roughly 934 and 949 MiB to 1,173 MiB each.
The jemalloc build now requests transparent huge pages for data and metadata.
The dirty and muzzy page decay settings remain at their defaults.

Two measured alternatives were left out.

- **6. Early linking.** Requiring a whole function of simple fixed-type
  local operands, allowing returns and delaying block uses, left just 1 of
  1,645,385 operands on the nine inputs and 14 of 1,300,696 on the 350
  corpus runs. Even the initial eligible runs covered only 7 and 86 operands.
- **7. Verification by construction.** Fixed simple forms covered 613,081
  operands on the nine. Omitting the final operand checks on all 631,648
  simple-form operands in a scratch build saved 7.8 ms inside verification
  before accounting for tracking and invalidating proofs. Keep the full check.

### Allocator tables with transparent huge pages

At `ff7dc4279` the boundary cleanup numbers its parameters once. A scratch
comparison against the old maps found the same ordered replacements on
the nine comparison inputs and 350 corpus runs. At `554ef0727` the first
flow suffix supplies the entry summary and exit summaries use dense rows.

Over five alternating dist rounds on CPU 7 with transparent huge pages
enabled, boundary cleanup reduced the sum of whole-run cycles by 1.84%
and the flow change saved a further 1.23% (median paired changes).
Together they saved 5.30% on the reader, 2.22% on `29fc463b`, 0.94% on
ceval, 0.60% on `c3c4c4e3` and 1.19% on SQLite, 3.10% in total.
All five inputs were compiled for Haswell tuned for znver4 with static
relocation. All 75 assemblies matched the baseline.

### Memory with transparent huge pages

`31b51c03d` against `_RJEM_MALLOC_CONF=thp:default,metadata_thp:disabled`, the same
dist binary at `554ef0727`, CPU 7, medians of three alternating pairs (five runs for the
peaks of the four smallest). This machine's kernel setting is `madvise`. All assemblies matched.
Cycles are user cycles only; the wall time also has the page faults saved in the kernel.

| Input | Peak RSS, MiB | Change | User cycles | Wall time |
|---|---:|---:|---:|---:|
| reader | 827.8 -> 882.5 | +6.6% | -6.2% | -8.8% |
| ceval | 254.1 -> 292.0 | +14.9% | -2.6% | -5.3% |
| `29fc463b` | 229.8 -> 251.3 | +9.4% | -2.4% | -3.6% |
| SQLite | 135.4 -> 155.4 | +14.8% | -1.2% | -1.8% |
| `c3c4c4e3` | 61.8 -> 75.2 | +21.7% | -0.4% | -0.6% |
| `1a09b112` | 37.7 -> 44.1 | +17.0% | -0.5% | -0.7% |
| `9f660cf2` | 32.8 -> 42.6 | +29.9% | -0.6% | -0.9% |
| `1bd95cf0` | 30.3 -> 40.2 | +32.7% | -0.6% | -1.1% |
| `ecaaa` | 23.6 -> 32.0 | +35.6% | -5.7% | -8.6% |
| one small function | 20.8 -> 30.0 | +44.2% | -13.0% | -9.8% |

The default stays on (decided 2026-12-25). Modules of several GB have not been measured.

### Larger gaps without a small fix

- [ ] Profile the allocator's block walk, especially `allocate_operation` and
  `pin_fixed_and_tied`, separately from lookahead.
- [ ] Measure the remaining boundary cleanup after rank 6, including the cost of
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
