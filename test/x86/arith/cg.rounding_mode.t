Setting the rounding mode at run time changes what llvm.get.rounding reads
back and how ordinary arithmetic rounds afterwards.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/rounding_mode.ll -o rounding.s
  $ cg_test.py ${TESTDIR}/rounding_mode_check.ll -o check.s
  $ cc -w check.s rounding.s -o check
  $ ./check
