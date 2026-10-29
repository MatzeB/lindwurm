Low-byte loads preserve masking, signed comparisons and memory ordering.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/load_narrowing.ll -o narrowing.s
  $ cg_test.py ${TESTDIR}/load_narrowing_check.ll -o check.s
  $ cc -w check.s narrowing.s -o check
  $ ./check

Shifts of loads by whole bytes read just the bytes they bring down.

  $ cg_test.py --check-regalloc ${TESTDIR}/load_narrowing_shifted.ll -o shifted.s
  $ cg_test.py ${TESTDIR}/load_narrowing_shifted_check.ll -o shifted_check.s
  $ cc -w shifted_check.s shifted.s -o shifted_check
  $ ./shifted_check
