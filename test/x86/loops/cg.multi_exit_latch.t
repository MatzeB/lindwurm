A three-exit loop reaches every latch and takes each exit. Branch inversion
must preserve the exit values for homogeneous and mixed input patterns.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/multi_exit_latch.ll -o latch.s
  $ cg_test.py ${TESTDIR}/multi_exit_latch_check.ll -o check.s
  $ cc -w check.s latch.s -o check
  $ ./check
