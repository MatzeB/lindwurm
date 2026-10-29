  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/nan_self_compare.ll" -o nan.s
  $ cg_test.py "${TESTDIR}/nan_self_compare_check.ll" -o check.s
  $ cc -w nan.s check.s -o check
  $ ./check
