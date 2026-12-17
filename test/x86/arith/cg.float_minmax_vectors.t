Vector floating-point minimums and maximums and their reductions, lane by
lane against the scalar intrinsics.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/float_minmax_vectors.ll -o minmax.s
  $ cg_test.py ${TESTDIR}/float_minmax_vectors_check.ll -o check.s
  $ cc -w check.s minmax.s -o check
  $ ./check
