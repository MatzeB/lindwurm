Inline assembly runs with its operands in the registers and memory its
constraints ask for, and what it clobbers survives around it.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/inline_asm.ll -o inline_asm.s
  $ cg_test.py ${TESTDIR}/inline_asm_check.ll -o check.s
  $ cc -w check.s inline_asm.s -o check
  $ ./check
