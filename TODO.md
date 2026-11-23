# Remaining port work

## Python reference pin

`python/` is a submodule of the Python repository, pinned to the revision the Rust port is compared
against (`git submodule status`). Currently `f0abfaf8` (Python main of 2026-11-04 morning): the whole-pipeline
assembly comparison `python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm` is exact there on all 557
compared files (the 2 errors are inputs real LLVM rejects too), and every `.mi` test with a RUN line passes
`target/debug/cg_test --check`. The pin moves forward one ported Python commit at a time (commit messages `Pin <sha>:`);
documentation, benchmark-log and test-only commits are taken along, and options that change no default output
(`90d06741`, `--no-place-fold`) are not ported. The comparison script runs `target/debug/cg_test`: rebuild it first, and use
a fresh WORKDIR (or `--refresh`) after moving the pin, since the oracle is cached there. Move it with `git -C python checkout <sha>` and commit `python`.

Extra comparison inputs: the `.ll` files of the benchmark runs (llvm-test-suite and external suites: cpython, zstd,
jemalloc, ...; 14,935 files, 2.6 GB, named by content hash) live on `nix76` in
`/home/matze/llparse_bench_state/data/` and are copied to `~/dev/llparse_bench_ll/` with
`rsync -a --include='*.ll' --exclude='*' nix76:/home/matze/llparse_bench_state/data/ ~/dev/llparse_bench_ll/`
(ssh config maps `nix76` to `nix76.local`; use `-e 'ssh -o HostName=nix76.lan'` when mDNS fails). Compare with
`python/.venv/bin/python scripts/llvm2mir_compare.py WORKDIR --asm --corpus ~/dev/llparse_bench_ll --sample N`.

Since pin `48b4ed13` Python's parser tests all parse in Rust too (Python's parser was made as strict as Rust's).
They expose gaps of llvm2mir on unusual inputs, compared after `isel.llvm2mir.llvm2mir`: metadata attached to a
declaration (`declare !dbg !6`), unnamed functions (`@0`, Python prints `__unnamed_N`), a named type nothing uses,
the operands of debug records (`g.metadata_as_value`) in `test/llvm_parse/debug_records.ll`, `globals.ll` and
`function_headers.ll`; `exceptions.ll` stops at `catchswitch` (no LLVM-to-MIR transfer), and the assembly of
`function_headers.ll` at a `coldcc` call ("calling convention is not planned yet").

Corpus sample at pin `f0abfaf8` (2026-11-23, `--sample 50 --seed 2026`): 44 exact, 4 differ, 2 fail in Python. All 4
differences start in strength reduction (other induction variables); every later stage matched on the 46 compiled
files. Smallest: `70350099…` (doom `st_lib.c`, 24 asm diff lines), then `7dcbf16b…`, `45d9b1b6…`, `d97e5e54…`.

Errors on the benchmark corpus are tracked in a ledger: `scripts/corpus_errors.py ~/dev/llparse_bench_ll/ledger`
compiles every file with the release `cg_test` and, for each failure, runs Python on the same file; a failure only
counts when Python succeeds (`rust-only`). `results.tsv` has a row per file, `summary.txt` the rust-only failures by
message. `--failing [--only REGEX]` reruns just the failed files (to check a fix), `--limit N` takes a prefix,
`--resume` continues an interrupted run. Fix one message per commit and rerun with `--failing --only`.

Status (Python `12cae39e`, 14,935 files, 2026-11-23): 14,892 compile; the 43 others fail in Python too (41 errors, 2
timeouts); no rust-only failure is left. This says nothing about the *assembly*: a file that compiles may still differ
from Python's (e.g. `inflate` after strength reduction, and the large files that are far from exact). Compare with
`scripts/llvm2mir_compare.py WORKDIR --asm --corpus ~/dev/llparse_bench_ll --sample N`. The slowest files take about a
minute or more in Rust (Python 16 s on the same): LSR rebuilds its description cache per step where Python keeps one manager
per function; making that faster changes the order of descriptions and so the output, so it is a fidelity task (see the
second agent's report: stage 2 was shelved because it moved 5 of 7 large files away from Python).

The x86 tables the Rust code uses are generated from the pin by `build.rs`, which also builds the
Python side's own tables (`make -C python`); the comparison scripts need `python/.venv` (symlink a venv).

The first phase targets Python's `ir/`, `mir/`, and `graph/` packages.
The Rust implementation has working foundations but does not yet provide full
parity with those packages. Implemented features and ownership invariants are
documented in [README.md](README.md).

## IR and graph utilities

- [ ] Port the dialect-independent printing hooks from `ir/print.py`;
  printing currently lives in the MIR layer.
- [ ] Port loop-tree verification from `graph/loops.py`, including structural
  invariants, reachability coverage, and cyclic strong connectivity.

## Machine IR

- [ ] Complete per-opcode property schemas and semantic verification. The
  reader recognizes generic opcode names, but checks beyond structural SSA
  are currently limited to core scalar/control-flow operations, constants,
  arbitrary values, state joins, and frame setup.
- [ ] Port target-independent register constraints, operand/result
  specifications, clobber modeling, and register verification from
  `mir/mioperation.py`, `registers.py`, and `verify_registers.py`. This should
  not require porting the x86 backend or register allocator.
- [ ] Complete state/stack validation and construction helpers, including
  the helpers in `mir/arbitrary.py`, `mistack.py`, and `state_join.py`.
  State types, symbolic stack objects, contents types, and frame declarations
  already have representations.
- [ ] Port jump-table modeling, declarations, printing, and verification from
  `mir/jump_table.py` and its parser/printer integration.
- [ ] Port `mir/output_blocks.py` handling.
- [ ] Port branch-probability estimation from `mir/branch_probability.py`.
  Explicit successor probabilities already parse, print, and receive basic
  validation.
- [ ] Complete Python-compatible attribute canonicalization, including
  omission of defaults; the Rust printer currently preserves written defaults.
- [ ] Extend compatibility tests beyond the counting-loop example. Its Rust
  output has been accepted and reproduced unchanged by the Python parser,
  verifier, and printer.

## Future region support

Nested regions are representable in a shared context. These extensions are
future work, rather than prerequisites for the current flat MIR port:

- [ ] Define and implement region deletion and teardown of nested containers.
- [ ] Define capture and dominance rules for values from enclosing regions.
  Verification currently expects definitions within the region being checked.
- [ ] Add nested-region text syntax when a dialect needs it.

## Scope boundaries

Register allocation, scheduling, and the x86 backend remain excluded from the
first phase. In particular, the reader rejects x86 imports and register syntax;
frame parsing does not handle pushed registers.

The MIR reader consumes `.mi`, not `.ll`, and its carrier source types remain
opaque spellings. The primary LLVM frontend has a module-owned value graph,
arbitrary-precision integer normalization, and exact floating-point bit
representations. Its current interfaces and limits are documented in
[doc/llvm_ir_model.md](doc/llvm_ir_model.md).

The standalone `llvm_ir`/`llvm_parse`/`llvm_print` path reads and round-trips
`.ll` text but does not feed MIR yet. LLVM work includes:

- [ ] Port the loop transformations in the first `cg_test.py` stage,
  `x86_strength_reduce`. The native pipeline includes loop preparation, LCSSA,
  recurrence analysis, countdown and scaled-address transformations, scalar GEP
  lowering, general formula generation/selection/application, DCE and a Python
  comparison driver. Detailed costs, remaining preparation and final-pass
  parity remain incomplete. See [the prioritized plan](doc/textual_removal_plan.md).

- [x] Replace retained instruction text in the primary LLVM model with typed
  opcodes/properties, linked operands, reciprocal use lists, and graph printing.
  The earlier syntax model and its compatibility reader/printer are removed.
- [x] Normalize wide integers exactly and represent floating constants by exact
  bits, with parsing and printing for LLVM floating formats.
- [x] Model attributes, metadata, global properties, and debug records as
  editable data in the primary model.
- [ ] Complete instruction, constant, function, attribute-placement, and
  intrinsic-specific semantic checks. Structural types, sizedness, SSA/CFG,
  and many per-opcode rules are checked, but verification is not complete.
- [x] Bind named references in the primary graph to module-owned type identity,
  with opaque-struct refinement, context-aware printing, and renaming that
  preserves identity. `Type::Named` remains for unresolved reader input.
- [x] Support byte-valued type/comdat names and distinguish named versus
  numbered type namespaces throughout reading and printing.
- [x] Provide named operand roles for every instruction family supported by
  the primary graph, sharing operand-count classification with construction.
- [ ] Extend checked graph editing operations beyond the currently supported
  common instructions and CFG transformations.
- [x] Migrate the existing strength-reduction pipeline and analyses from
  `syntax` to the primary graph, replacing historical textual test oracles.
  Missing transformation algorithms remain separate from representation migration.
- [ ] Integrate LLVM functions and globals with the Rust MIR transfer path.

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

## MIR tests (`test/x86/**/*.mi`)

548 of 550 pass `cg_test --check`; `arith/wide_atomic.mi` and `odd_wide_atomic.mi` have no RUN line
(they are inputs of the prysk tests `cg.wide_integers.t`, `cg.wide_memory.t`, which Rust has not run:
Rust's error text has a `cg_test:` prefix where Python prints `ValueError:`).
Intentional differences from Python (real LLVM's `llvm-as` rejects both inputs too, so the two corpus
parse errors stay): `test/llvm_parse/function_headers.ll` has attributes no LLVM keyword exists for
(Python accepts any word), and `debug_records.ll` has a `uselistorder` whose index count includes
debug-record references (LLVM does not count them).
Design note: the policy overrides of a run live in a thread-local (`policy::set_active_overrides`)
because several stages build their policy from the module; passing them explicitly would be cleaner.
