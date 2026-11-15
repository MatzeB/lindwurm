# Tests

AGENTS.md has the rules for writing and updating tests; doc/mir_tests.md
describes `.mi` tests. This file says where tests live and what the
environment needs.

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

## Running

`scripts/test.sh` sets `PRYSK_SHELL="$(command -v bash)"`: the `.t` files are
bash, and pytest-prysk would run them with `/bin/sh`, dash on Debian. Test
paths among its arguments replace the default `test/ ir/tests/`, so `bash
scripts/test.sh test/x86/conditions/cg.cmov_conversion.t
test/x86/isel/pass_abs.mi` runs just those two; other arguments, such as `-k`
or `--update-mi`, go to pytest as well. The full run, without arguments,
passes `--require-prysk` and fails if no `.t` test ran.

Every test has 300 seconds (`timeout` in `pyproject.toml`, from
pytest-timeout), so a hang fails rather than holding up its worker and the
run. For the same reason the IR classes of `ir/` and `llvm_ir/` keep their
`repr` short: pytest takes the repr of whatever a failing test had in reach,
and a generated dataclass repr that follows operands to their uses and back
does not come to an end. A new field that links back or sideways needs
`field(repr=False)`; `test/unit/test_repr.py` checks.

## Environment

Two traps of the environment, handled in the repository: pytest-prysk skips
every `.t` file whose absolute path has a hidden directory, a checkout below
`~/.local` for instance, so `conftest.py` collects those whose path inside
the repository is not hidden; and `test/` is a regular package
(`test/__init__.py`), since a namespace package loses to the standard
library's `test` package that Nix's Python installs, and `test.mir.fixtures`
would not import. The `.t` files need bash, `cc` and grep (`grep -qw flag
/proc/cpuinfo` for CPU features), not `rg`.
