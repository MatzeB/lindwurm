Named register operands follow their LLVM types, including copies in both
directions and a tied input/output.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_named_width.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/inline_asm_named_width_check.ll" -o check.s
  $ cc -w -pie implementation.s check.s -o check
  $ ./check
