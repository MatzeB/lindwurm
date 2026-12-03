Scalar floating-point minimums and maximums, expanded into compares and
selects, against IEEE answers for every pair of edge values.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/float_minmax.ll -o minmax.s
  $ cg_test.py ${TESTDIR}/float_minmax_check.ll -o check.s
  $ cc -w check.s minmax.s -o check
  $ ./check
