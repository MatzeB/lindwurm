A computed-goto loop preserves call order, accumulator, PC and stack state.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_dispatch.ll -o dispatch.s
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_dispatch_check.ll -o check.s
  $ cc -w dispatch.s check.s -o check
  $ ./check
