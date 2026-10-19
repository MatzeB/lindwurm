Saving and restoring the stack pointer around variable-length arrays releases
each array, reuses its memory and keeps the arrays a call still reads.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/stack_save.ll -o stack_save.s
  $ cg_test.py ${TESTDIR}/stack_save_check.ll -o check.s
  $ cc -w check.s stack_save.s -o check
  $ ./check
