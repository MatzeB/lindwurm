  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_compare.ll" -o compare.s
  $ cg_test.py "${TESTDIR}/wide_compare_check.ll" -o check.s
  $ cc -w compare.s check.s -o check
  $ ./check
