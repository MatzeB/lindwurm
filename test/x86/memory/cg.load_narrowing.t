Low-byte loads preserve masking, signed comparisons and memory ordering.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/load_narrowing.ll -o narrowing.s
  $ cg_test.py ${TESTDIR}/load_narrowing_check.ll -o check.s
  $ cc -w check.s narrowing.s -o check
  $ ./check
