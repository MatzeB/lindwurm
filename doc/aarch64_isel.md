# AArch64 integer instruction descriptions

`make generated-aarch64` builds just the AArch64 tables, and
`make generated` builds both targets. The shared readers in `llvmtables/`
consume LLVM's records and inferred effects from the flake's
`tablegen-aarch64` package. For local inputs set `LLPARSE_AARCH64_JSON`
and put `AArch64GenInstrInfo.inc` beside it or set
`LLPARSE_AARCH64_INSTR_INFO`.

The writers in `aarch64/llvmtables/` emit the following modules in
`aarch64/gen/`.

- `registers.py` has integer registers, their classes in LLVM allocation
  order and NZCV. Each X register overlaps its W register and a second
  unit for the high half. Only the low half is independently addressable.
  FP and LR have the assembly spellings x29 and x30.
- `instructions.py` contains the real LLVM instructions listed in
  `OPCODES` in `make_instruction_defs.py`. Add a name there to use an
  existing layout. Generation fails on unsupported operands, constraints
  or effects. MOVK ties Rd to src. SUBS defines NZCV in addition to Rd.
  RET reads Rn and its exit edge carries state.
- `features.py` gives per-CPU defaults and transitive ISA implications
  by feature spelling. `policy.py` applies signed changes in order.
  Removing a feature removes all features that imply it. The defaults
  are Neoverse V2 on Linux and Apple M1 on macOS. Clang spells the latter
  `apple-a14`. Both spellings are accepted. Unknown CPU, feature and
  function attribute names are errors. Recognizing `+sve` and
  `vscale_range` in integer functions implies no vector support.

## Function attributes

Register-only leaves accept `uwtable`, `optnone`, `optsize` and `minsize`
without acting on them yet. Clang requests `ssp` even on macOS functions
without a stack frame. Neither `ssp` nor `sspstrong` needs a guard on
these leaves. When lowering starts accepting allocas it must refuse any
function that needs a guard until it can emit one. The unconditional
request `sspreq`, stack probing (`probe-stack`) and register clearing
(`zero-call-used-regs`) are refused by name.

## Registers and operands

GPR32 and GPR64 encode register 31 as zero. Their `sp` variants encode
it as the stack pointer. The two have disjoint units. The `common`
classes exclude both. A copy uses ORR with a zero first input and no
shift, or ADD with immediate zero if either register is SP. A single
instruction cannot copy between SP and the zero register.

A shifted register contributes one register use and an integer property
with the shift kind in bits 7:6 and amount in bits 5:0. Only the logical
forms allow rotate right. ADD immediate has a 12-bit value and a shift
of 0 or 12. MOVZ and MOVK shift a 16-bit field by multiples of 16.
`operands.py` checks these encodings.

Keep X16 and X17 available for linker stubs and reserve the platform
register X18 on both systems. Reserve FP and LR for now, even though LLVM
can allocate LR. The return convention needs the caller's LR as a fixed
entry argument, a fixed input to RET and a value preserved through the
exit block like other callee saves. A call clobbers LR. Frame lowering
must be able to save FP and LR together in the frame record.
