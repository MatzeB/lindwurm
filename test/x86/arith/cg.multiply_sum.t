  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/multiply_sum.ll" -o multiply.s
  $ cg_test.py "${TESTDIR}/multiply_sum_check.ll" -o check.s
  $ cc -w multiply.s check.s -o check
  $ ./check
