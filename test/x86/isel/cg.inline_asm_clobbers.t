Inline assembly may write its clobbers before it reads its operands: no
operand or result sits in a clobbered register unless its constraint fixes
it there, and the value read through such a fixed operand survives.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/inline_asm_clobbers.ll -o clobbers.s
  $ cg_test.py ${TESTDIR}/inline_asm_clobbers_check.ll -o check.s
  $ cc -w check.s clobbers.s -o check
  $ ./check
