Atomic operations return what memory held and leave what they wrote.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/atomics.ll -o atomics.s
  $ cg_test.py ${TESTDIR}/atomics_check.ll -o check.s
  $ cc -w check.s atomics.s -o check
  $ ./check
