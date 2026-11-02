# Request for the Python repository: one shared module for the dump adjustments

The Rust repository generates its x86 tables from the same LLVM TableGen dump as Python
(`scripts/generate_x86_tables.py`, doc/x86_tables_plan.md). Registers, features, operand
processing and the trait/control-flow mapping are ported. What is not, and should not be written
twice, is the hand-curated *patching of the dump*: the facts the dump gets wrong or leaves out.
Please move it into **one self-contained file** that the Rust repository can copy verbatim from
time to time (and that Python keeps importing).

## What goes into the file

Suggested path: `x86/llvmtables/dump_adjustments.py`. Standard library only (`copy`, `json`, `re`,
`dataclasses` if needed). **No imports from the repository** (`mir`, `ir`, `x86`, ...), no Python
operand classes, no output formatting. Work on the dicts of the `llvm-tblgen --dump-json` output
(`data[name]` = record, `record["!superclasses"]`, ...).

From `make_instruction_defs.py` (moved, not copied; `make_instruction_defs.py` imports it):

- `NO_STATE`, `LOAD_ONLY`, `_EFFECT_FIELDS`, `apply_llvm_effects`
- `adjust` (everything in it: MayLoad/MayStore lists, MXCSR drops, VEX/EVEX moves, calls, TLS,
  tail calls, FP control/status words, TRAP, the `_INVOKE` clones, ...)
- `evex_pairs` with `_EVEX_CLASSES`, `_EVEX_NAME`, `_encoding`, `_operands_match`, and
  `model_evex_like_vex`
- `control_flow_shape`, changed to take the set of TableGen operand type names that are branch
  targets (`brtarget`, `brtarget8`, `i8imm_brtarget`, `brtarget16`, `brtarget32`) instead of
  looking them up in `OPERAND_TYPES`, which stays Python-specific
- small helpers they need (`is_a`, `iname`, `_split_form`)
- `instruction_flags.parse` and `FLAGS` (the `X86GenInstrInfo.inc` reader)

Public entry points the Rust generator will call:

    parse_instruction_flags(lines) -> dict[str, list[str]]
    adjust_instructions(data, flags) -> None      # adjust() then model_evex_like_vex(), in place
    evex_pairs(data) -> dict[str, str]
    control_flow_shape(instance, branch_target_types) -> str | None
    BRANCH_TARGET_TYPES                           # the set above, so both sides agree

## Constraints

- Behavior-preserving: `x86/gen/instructions.py` and `asm2mir/gen/table.json` must come out
  byte-identical (`make generated`, then diff).
- The module's docstring says it is copied into the Rust repository (as
  `scripts/x86_dump_adjustments.py`) and must stay self-contained; changing a table in it means
  copying the file again.
- Keep the *reasons* in comments next to each entry, as now: the Rust side reads them too.

## On the Rust side after the move

`scripts/x86_dump_adjustments.py` is the copy (header: the Python commit it comes from). The
generator imports it instead of the Python repository; `--check-python REPO` remains an optional
cross-check of operand processing, and the Python repository is no longer needed to generate.
