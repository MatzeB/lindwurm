Computed gotos that several indirectbr enter: every handler of an
interpreter dispatches itself, and the indirectbrs list different targets.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirectbr_multi.ll -o multi.s
  $ cg_test.py ${TESTDIR}/indirectbr_multi_check.ll -o check.s
  $ cc -w check.s multi.s -o check
  $ ./check
