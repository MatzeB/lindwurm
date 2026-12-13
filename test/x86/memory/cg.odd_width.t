Stores of truncated integers preserve the bytes outside their store size.
The i36 store also clears the padding bits in its last byte.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_width.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_width_check.ll -o oracle.s
  $ cc -w subject.s oracle.s -o check
  $ ./check
