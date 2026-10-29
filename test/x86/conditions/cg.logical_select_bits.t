Logical selects with truncated conditions must ignore defined high bits.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/logical_select_bits.ll -o subject.s
  $ cg_test.py ${TESTDIR}/logical_select_bits_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
