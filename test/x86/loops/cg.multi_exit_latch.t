A three-exit loop reaches every latch and takes each exit. Branch inversion
must preserve the exit values for homogeneous and mixed input patterns.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/multi_exit_latch.ll -o latch.s
  $ clang -O2 ${TESTDIR}/multi_exit_latch_check.c latch.s -o check
  $ ./check
