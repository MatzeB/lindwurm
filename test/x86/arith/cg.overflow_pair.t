Overflow intrinsics of i128 whose pair is returned or passed whole give the
parts their extracted form gives.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/overflow_pair.ll" -o pair.s
  $ cg_test.py --check-regalloc "${TESTDIR}/overflow_pair_check.ll" -o check.s
  $ cc -w pair.s check.s -o check
  $ ./check
