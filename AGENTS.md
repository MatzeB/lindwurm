# AGENTS.md — llparse

LLVM IR parser and experimental x86-64 backend: LLVM IR is transferred to
generic MIR, which is legalized and selected to x86 MIR, then scheduled,
register allocated and emitted as assembly.

This file is loaded into every agent's context, so it holds only what every
task needs: commands, rules and traps, each with a pointer to its long
form. Add a rule and a pointer here, and the explanation there.

## Quick start

```bash
bash scripts/test.sh        # pytest: .t, .mi and Python tests in test/
bash scripts/lint.sh        # make generated, ruff format + check, identity check, ty check
```

After a series of code changes, always run linting and tests before considering
the task complete.

**Python 3.12+ required**; `.venv/` (the dev env with tools + deps) is 3.14.

## Map

Packages, in the order code flows through them (a module's docstring says
what it holds): `llvm_parse/` reads `.ll` into the `llvm_ir/` model and
`llvm_print/` prints it; `llvm_analysis/` and `llvm_transform/`
work on LLVM IR (loop strength reduction); `isel/` transfers it to generic
MIR, legalizes and rewrites that; `mir/` is the machine IR, built on the
generic `ir/`, with its text form in `mir_parse/` and `mir_print/`;
`ir_transform/` (placement, CSE), `scheduler/`, `regalloc/` and `graph/`
(CFG analyses) are target-independent; `x86/` is the target (selection,
combine, allocation hooks, frame, emission), `aarch64/` the second one (its
selection in `aarch64/isel/`, instruction lists in
`aarch64/instruction_lists.py`); `debuginfo/` writes DWARF for
emission behind a small target protocol and reads it back for tests;
`asm_emit/` writes what an object format (ELF, Mach-O) needs around a
target's instructions: sections, symbols, data; `passes/` runs the stages.

The pipeline is one list, `_PIPELINE` in `x86/passes.py`, which
`cg_test.py --list-passes` prints: strength reduction on LLVM IR →
`llvm2mir` → call rewrites, vector legalization, switch and generic
lowering, ABI and scalar legalization, late simplification on generic
MIR → `x86_select_instructions` → combine, critical edge splitting, placement
with CSE, cmov conversion → scheduling, reassociation → register
allocation → frame layout, prologue/epilogue → late combine, tail
duplication, block merging, block layout, false dependencies → emission.
`check_function()` of `mir/verify.py` checks the CFG after every MIR pass
and the entire IR and analysis cache at phase boundaries (after every
pass with `--verify-each`). See doc/analysis_manager.md for sharing analyses
and marking preservation. Unmarked results are discarded.
doc/passes.md says what each pass needs, leaves and is for.

Entry points, all usable directly on `.ll` files (`--help` has the options):

- `cg_test.py`: LLVM/MIR pass driver and assembly emission (`--run-pass`,
  `--start-*`, `--stop-*`, standalone captures; doc/mir_tests.md)
- `llpc_backend.py`: Clang external code-generator entry point for textual LLVM
  IR (`-fcodegen-executable`; doc/external_backend.md)
- `simplify_test.py`: prints simplified generic MIR; `--combinespec` checks
  the rules against combinespec's examples
- `scripts/bench.py`: builds, checks and times benchmarks with our backend
  against `llc -O3`, GCC or another checkout, with the flake's pinned
  toolchains and DynamoRIO (doc/bench.md); `scripts/bench_diff.py` compares
  instruction classes per function. It has no `-j`: `--build-jobs`,
  `--profile-jobs` and `--remote-jobs` bound each resource, and their
  defaults suit counting and timing alike (doc/bench.md, "What runs side
  by side")
- `scripts/dwarf_compare.py`: our DWARF against llc's, and the check that
  debug info does not change our code (doc/debug_info.md)
- `scripts/probe_check.py`: the same for pseudo probes, after a change to a
  pass that joins, copies or removes blocks (doc/pseudo_probes.md)
- `scripts/determinism_check.py`: compiles inputs under several seeded hash
  orders and reports outputs that differ (doc/determinism.md)
- `scripts/checkout_compare.py BASE [NEW]`: compares two checkouts'
  generated files, pass list, assembly over test/ and `--corpus` inputs,
  and MIR dumps, with refusals and crashes on either side; `--quick` takes
  about a minute. For changes that must leave the output alone
- `scripts/import_report.py`: which modules importing `cg_test`,
  `llpc_backend` and `mir_parse.parse` loads, and how long each takes
- `scripts/aarch64_run.py`: links AArch64 Linux assembly, objects or IR
  and runs the program under QEMU, in `nix develop .#aarch64`
  (doc/aarch64_testing.md)
- `scripts/abi_fuzz.py`: links callers and callees of random signatures,
  compiled by us and by llc, in all four ways (doc/abi_fuzz.md); run it
  after a change to calling conventions, calls or argument legalization
- `scripts/regalloc_fuzz.py`: random functions full of inline assembly,
  crossing joins, irreducible loops and calls, compiled with
  `--check-regalloc` and run against llc (doc/regalloc_fuzz.md); run it
  after a change to register allocation, edge copies or inline assembly
- `scripts/integer_sweep.py`: every LangRef integer instruction and
  intrinsic at i1 to i128 and i33, what we refuse and whether the rest
  computes llc's values, for AArch64 under QEMU or x86 (its docstring)
- `scripts/lsr_compare.py`: our strength reduction decisions against those
  of an `opt` built with assertions (`LSR_OPT=...`)

## Documentation

`doc/` has one design document per topic: what a pass does, why it is shaped
the way it is, and what is left. `head -1 doc/*.md` prints their titles;
read the one of an area before changing it.

- A module's docstring states its interface and requirements; the document
  behind it holds the algorithm, the reasoning and the ideas. Keep both in
  step with the code.
- Generic documents stay target-neutral; what a target adds goes into
  `doc/<target>_<topic>.md`.
- Design documents carry no benchmark results: those date quickly and go
  into `doc/benchmark_log.md`, with the commit they measure.
- Other notes: `analysis/README.md`, `asm2mir/README.md`,
  `x86/llvmtables/README`, and `TODO.md` for open work.

## Tests

- **LLVM IR, never C**: new tests and runtime checkers are `.ll` modules. A
  checker has a `main`, reports named failures through a `check` helper and
  `puts`, and returns the number of failures. Compile it and the tested
  module with `cg_test.py` and link their assembly with `cc -w`;
  `test/x86/emit/global_data_check.ll` shows the style.
- **`.t` files** are [prysk](https://www.prysk.net/) tests in bash, next to
  their `.ll` inputs. One puts the repo root on `PATH` (`${TESTDIR}/../..`
  or `${TESTDIR}/../../..`, by depth), runs an entry-point script and
  compares stdout literally, so expected output is regenerated, not
  hand-edited: a failing test leaves `foo.t.err`; after an intended change,
  move it over `foo.t` and read `git diff` to check that only the expected
  lines moved (`prysk --shell="$(command -v bash)" -i -y foo.t` does the
  same in place). They need bash, `cc` and grep (`grep -qw flag
  /proc/cpuinfo` for CPU features), not `rg`.
- **`.mi` files** are MIR tests without a `.t` wrapper: a `// RUN:` line
  with driver options, the input functions, and after each function a
  `// ```output` block of comment lines holding what it prints. pytest
  collects every `.mi` with a RUN line; one without is an input of other
  tests. A single-pass test is such a file, and so is a test of the emitted
  assembly, captured right after `llvm2mir` and run to emission
  (`*_asm.mi`). `cg_test.py --update FILE.mi` or `pytest --update-mi
  FILE.mi` rewrites the blocks; a failed check leaves `FILE.mi.err`, the
  file an update would write. See doc/mir_tests.md.
- **MIR text** (doc/mir_syntax.md has the grammar): SSA values are `%name`
  (unnamed `%0`, `%1`, ...), physical register operands `$x.rdi`, register
  constraints in types `x.rdi`, named constants in dialect namespaces
  (`$g.slt`, `$x.sign`), register classes lowercase and dialect-qualified
  (`x.gr64`), subregister indices type parameters (`x.gr64<sub_32bit>`).
  A block starts with `^label(...):` and runs to the next label or the
  function's closing brace, its operations indented two spaces. Comments
  and `// RUN:` headers use `//`; address operand references such as `#0`
  remain valid. A standalone file uses `func @name`, needs file-level
  `target triple` and `target datalayout` declarations, and has the
  extension `.mi`: `.mir` is reserved for LLVM MIR and rejected.
- **Where tests go**: `test/` is organized by topic (`test/README.md` has
  the directories); file names keep their prefix (`cg.`, `parser.`, ...).
  A `.t` keeps its inputs, `_check.ll` checkers and `_sse4`/`_avx` variants
  in its own directory. An input that tests of different areas read goes to
  `test/inputs/`, one shared within `test/x86/` with the majority
  (`${TESTDIR}/../isel/foo.ll`). The tests that cover every LLVM module
  search all of `test/` except `test/unit/`, so a new input anywhere is
  picked up. Python unit tests stay in `test/unit/` and `ir/tests/` and
  name inputs relative to `test/`.
- **Running**: test paths given to `scripts/test.sh` replace the default
  `test/ ir/tests/`, and other arguments (`-k`, `--update-mi`) go to pytest;
  the full run fails if no `.t` test ran. Every test has 300 seconds.
- **Short `repr`**: a new field of an `ir/` or `llvm_ir/` class that links
  back or sideways needs `field(repr=False)`, or pytest's repr of a failing
  test's objects does not come to an end; `test/unit/test_repr.py` checks.

## Code style

- Avoid inner functions unless a closure is essential. Prefer module-level
  helpers with explicit state arguments or methods on a context object,
  especially in hot paths: nested definitions create a function on each outer
  call, and captured state adds closure access overhead in CPython. Measure
  performance-sensitive changes rather than assuming a speedup.
- Add `from __future__ import annotations` at the top of every source file
- Use `@dataclass(slots=True)` for all dataclasses
- Type hints required for all function signatures (`ty check` enforces this)
- Do not define `__all__` — we never use `from x import *`
- Suppress typechecker diagnostics with `# ty: ignore[rule-name]`, using the
  rule name ty prints. A bare `# type: ignore` also works, but the mypy-style
  `# type: ignore[attr-defined]` silently does nothing — ty only recognises its
  own rule names inside the brackets.

## Non-obvious conventions

Each is the rule; the reasons and details are in the docstring or document
it names, next to the code that enforces it.

- **Op identity**: `OperationName`, `Value` and `Block` use
  `object.__eq__`/`__hash__` — always compare with `is`, never `==`
  (`test/unit/test_identity.py` checks subclasses).
- **Identity keys**: use objects with identity equality directly as
  dict/set keys; for unhashable or value-equal objects use
  `identity_key(obj)` from `llvm_ir/identity.py`. Never a raw `id(obj)`: it
  does not retain the object, and lint (`scripts/check_identity.py`)
  rejects it. A reviewed exception needs `# id-ok: reason` on the use's
  line or the comment line before it.
- **No order from sets**: a set of identity-hashed objects iterates by
  address and a set of strings or enums by `PYTHONHASHSEED`, so their order
  changes from run to run. Where an order can reach output, names, ranks,
  tie-breaking or decisions, iterate an ordered source (function or block
  order filtered by membership, `dict.fromkeys`) or sort by a stable key,
  never by `id()`/`hash()`. `scripts/determinism_check.py` compiles under
  seeded identity hashes (`LLPARSE_HASH_SEED`) and compares; see
  doc/determinism.md.
- **SSA definitions**: block arguments and operation results are `Value`s
  with `owner: ValueProducer` and `number: int`. `Block` and `Operation`
  are producers; blocks use the reserved `BLOCK` opcode. Dispatch on
  `value.owner.name`, or check the owner's class for block- or
  operation-specific fields. `value_block(value)` gives the defining block,
  or `INVALID_BLOCK` for a detached operation.
- **Operand lists**: `Operation.operands` holds instruction inputs as
  `OpOperand`s. `Block.ins` and `Block.outs` hold `BlockEdge`s, whose
  `BlockEdgeOperand`s feed the destination's block arguments; edge uses
  occur after the source terminator's results are defined.
  `ControlFlowShape` on an opcode describes its ordered outgoing edges;
  branch targets are implicit (`mir/mioperation.py`). A `NORETURN`
  terminator has no edge, so a backwards CFG walk starts from every block
  without successors.
- **Block arguments, no phis**: an LLVM `Phi` is a `Block.arguments` entry
  fed by operands on the incoming edges (doc/isel.md).
- **IR mutation**: use the helpers of `ir/mutate.py` (`replace_uses_with`,
  ...) or `Operand.set()`/`clear()`, never `value` and use lists directly.
  Unresolved or cleared operands hold `INVALID_VALUE`, detached operations
  `INVALID_BLOCK`; compare these sentinels by identity.
- **State orders side effects**: a side-effecting operation takes a state
  operand and produces a state result. A new one must thread state, or CSE
  and scheduling reorder it. Most blocks have a leading
  argument of `StateType`; a block split into an edge has no arguments,
  and what passes later put there (copies, reloads, prologue stores) reads
  a state of the blocks above it. The verifier does not require the
  argument.
- **Unscheduled lists have no order**: before `SCHEDULED`, a position in
  `block.operations` means nothing, except that the terminator is last
  (`Block.terminator()`). Do not read positions or search a list for an
  anchor: insert with `append_operation()` of `isel/rewrite_utils.py`. A
  pass whose result follows its visiting order calls
  `sort_into_definition_order()` first (`mir/definition_order.py`), and one
  that walks a use list for more than membership sorts what it finds by
  position. `Block.ins` has no order either (`sort_incoming_edges()`).
  `test/mir/test_mir_roundtrip.py` fails if a dump read back after any pass
  changes the assembly.
- **Typed properties**: `Operation.properties` is `object`; read it with
  `op.props(PropertiesType)`, which checks and narrows. Generic builders
  take completed property records. Every generic opcode has a declared
  properties class (`isel/generic_ops.py`,
  `isel/generic_ext_ops.py`; plain `MIOperationProperties` where operands,
  types and edges say everything), with no dynamic dictionaries or origin
  chains. For a field contract shared across generated property classes,
  cast to the narrow protocol in `x86/operands.py` or `mir/mioperation.py`,
  never to `Any`. An operation owns its properties object: give a new
  operation a copy (`piece_properties()`, `replace()`), never another's
  object; the full verifier reports two operations sharing one.
- **Operands carry constraints**: every MIR operand has an entry in
  `operand_constraints()`. Add and remove operands with `add_mi_operand()`
  and `remove_mi_operands()`, never the raw `ir/` equivalents; a generic
  pass that reshuffles operands takes an `OperandsRemapped` hook
  (`remap_mi_operands()`). An operand named by `MIOperandSpec.operand_index`
  can never move; indices held per operation are remapped through
  `ReferencesOperands`. All of these are in `mir/mioperation.py`.
- **Clobbers and calls are two traits**: `MI_CLOBBERS` (overwrites the
  registers of its `clobbers` mask, read with `clobbered_register_units()`)
  and `IS_CALL` (calls other code: aligned frame, return address,
  `vzeroupper`, unwinding), both in `mir/mioperation.py`. Calls have both,
  inline assembly only clobbers; test the one the code depends on.
- **Constants**: the parser normalizes LLVM constants (`ConstantInt` holds
  the signed value of its width, `ConstantFP` the encoding in its type's
  format, a scalar `zeroinitializer` becomes that scalar's zero). Create
  module-owned literals through `module.constants`; do not mutate pooled
  contents, and do not assume identity for unpooled ones
  (doc/llvm_constants.md). Generic MIR has `I_IConst`, `I_FConst`,
  `I_UndefValue` and `I_PoisonValue`; `I_Constant` keeps an LLVM payload
  only for the rest, and a scalar payload is rejected. Build them with
  `build_iconst()`, `build_fconst()`, `build_constant()` of
  `isel/generic_build.py`, read them with
  `g.int_constant()`/`g.float_constant_bits()`.
- **Invokes and landing pads**: an `invoke` is its call as terminator,
  `outs[0]` normal and `outs[1]` its own landing-pad block; there is no
  `landingpad` operation. The pad's arguments arrive from the unwinder and
  its edge feeds them ARBITRARY values that are never transferred: do not
  replace such an argument by what its edge passes (`is_landing_pad()`).
  See doc/x86_isel.md.
- **Flags cannot be copied or spilled** (`UNSPILLABLE_REGISTERS` in
  `x86/regalloc.py`): flag lifetimes must not overlap. The scheduler moves
  or rematerializes flag definitions (`x86/flags.py`,
  `scheduler/flag_repair_design.md`); what it cannot recover is rejected.
- **Verification and printing are two layers each**: `ir/verify.py` and
  `ir/print.py` know structure and format only; `mir/verify.py` and
  `mir_print/print.py` add the machine side (constraints, ties, state,
  generic types, dominance, value names; doc/mir_verify.md). In verifier messages use
  `describe_operation()` and `ctx.block_name(block)`; other MIR diagnostics
  use `get_value_name(block)`.
- **Function attributes are checked**: `x86_policy()` refuses a function
  with an attribute it does not know (`check_attributes()` in
  `x86/policy.py`). Add a new attribute to one of its lists with the
  reason, rather than dropping the check.
- **Metadata** is carried, not interpreted (`llvm_ir/metadata.py`); its
  objects compare and hash by identity, so compare explicit fields when
  content matters.
- **Symbolic addresses**: wrap decoded global symbol names in `SymbolName`
  (`mir/symbol.py`) at parser and LLVM-to-MIR boundaries.
- **Generated files**: `x86/gen/`, `aarch64/gen/`, `asm2mir/gen/` and `llvm_ir/gen/`
  come from `make generated` and are gitignored. Do not edit them. An x86
  instruction that should not take the state LLVM's side effects imply goes into
  `NO_STATE` in `x86/llvmtables/make_instruction_defs.py` with the reason
  (`LOAD_ONLY` for a pseudo that only loads); see `x86/llvmtables/README`.

## Git history

- Commit substantial completed chunks of work without waiting for a separate
  request to commit.
- Keep `main` history linear. Always rebase branches onto `main` before
  integrating them, and fast-forward `main`; never create merge commits.
- Use `git pull --rebase` when updating from a remote; do not use merge-based
  pulls.

## Commit messages

- If an AI assistant was used for substantial implementation work, include a
  `Co-authored-by:` trailer with its identity, for example
  `Codex <codex@openai.com>` or `Claude <noreply@anthropic.com>`.
- Commit messages may be verbose when that improves clarity.
- User preference: use detailed commit messages with bullet points in the body.
- User preference: do not mention routine/normal testing activity in commit
  messages.
- User preference: keep commit message line length to 80 characters.
- Do not use multiple `-m` options with `git commit`; write the commit message
  via a single message source (for example, an editor or `-F`).
