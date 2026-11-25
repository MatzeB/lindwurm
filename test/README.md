# Tests

AGENTS.md has the rules for writing and updating tests; doc/mir_tests.md
describes `.mi` tests. This file says where tests live. How they run is
explained where it happens: `scripts/test.sh`, `conftest.py`,
`test/__init__.py` and the `timeout` of `pyproject.toml`.

## Directories

`test/` is organized by topic; file names keep their prefix (`cg.`, `parser.`,
...), so a name alone still finds a test:

| Directory | Contents |
|---|---|
| `test/llvm_parse/` | `.ll` scanner, parser and printer: `parser.*`, `scanner.*`, print roundtrip, use lists, annotations, data layouts |
| `test/asm2mir/` | Importing LLVM's assembly, and the inputs only its corpus uses |
| `test/simplify/` | `simplify_test.py` on generic MIR |
| `test/mir/` | MIR printing, parsing, `cg_test.py --run-pass`, verification of hand-written MIR, the MIR dump roundtrip of every `.ll` |
| `test/inputs/` | Programs that tests of several areas, docs or tools share (`euclid`, `queens`, `abs`, `minimal`, ...) |
| `test/x86/isel/` | Single-pass `.mi` tests of instruction selection, by operation |
| `test/x86/schedule/` | Single-pass `.mi` tests of the scheduler |
| `test/x86/address/` | Addressing modes, `lea`, GEP offsets |
| `test/x86/arith/` | Arithmetic, division, extensions, demanded bits, conversions, intrinsics |
| `test/x86/memory/` | Read-modify-write, store merging, masked memory, narrow memory operations |
| `test/x86/conditions/` | Single-pass `.mi` for flags, conditions, selects, cmov conversion and switches; `*_asm.mi` for emitted assembly; `.t` for CLI integration |
| `test/x86/loops/` | Single-pass `.mi` placement/hoisting; `*_asm.mi` for LLVM strength reduction and scheduler/allocation interactions in the assembly |
| `test/x86/calls/` | Single-pass `.mi` call lowering, ABI, selection and invoke allocation; `*_asm.mi` for emitted calls, tail jumps and exception tables; `.t` for running unwinding |
| `test/x86/regalloc/` | Single-pass allocation, spilling and rematerialization; assembly integration |
| `test/x86/regalloc_loops/` | Single-pass loop allocation; assembly guards for cold frames and saved-register restoration |
| `test/x86/frame_layout/` | Single-pass frame/edge/epilogue/dependency tests; assembly integration and CLI guards |
| `test/x86/vector/` | Single-pass `.mi` SSE/AVX legalization, selection, spills and `vzeroupper`; `.t` feature diagnostics and approved guarded division oracle |
| `test/x86/emit/` | Assembly directives/relocations, pools, global data and whole programs as `*_asm.mi`; driver options as `.t`; TLS pass captures |
| `test/determinism/` | Output under seeded hash orders (`LLPARSE_HASH_SEED`, doc/determinism.md) |
| `test/debuginfo/` | Debug information: clang `-g` inputs and `*_asm.mi` captures whose postamble is the DWARF read back (`--dwarf-dump`) |
| `test/bench_external/` | A small external benchmark flake for `scripts/bench.py --external-flake` (doc/bench.md) |
| `test/unit/` | Python unit tests; `ir/tests/` has those of the generic IR |

A `.t` keeps its inputs, `_check.ll` runtime checkers and `_sse4`/`_avx`
variants in its own directory; a checker is an `.ll` module with a `main`
(see `test/x86/emit/global_data_check.ll`: loads, `icmp`, a `@check` helper
that `puts` the failed check's name, exit status = number of failures),
compiled by `cg_test.py` like the module under test. An input that tests of
different areas read goes to `test/inputs/`, and one shared within `test/x86/` goes
with the majority, referenced as `${TESTDIR}/../isel/foo.ll`. Tests that
cover every LLVM module (`test/unit/test_print_roundtrip.py`, `llvm_uses.t`,
`test_mir_roundtrip.py`, `test/unit/test_llvm2mir.py`) search all of `test/`
except `test/unit/`, so a new input anywhere is picked up. Python unit tests stay in `test/unit/` and
`ir/tests/`, and name inputs relative to `test/`. The target-neutral allocator
reconciliation cases and their shared stub helpers live in
`test/unit/test_reconcile.py`.
