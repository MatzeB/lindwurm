  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/load_arm_select.ll" -o selects.s
  $ cg_test.py "${TESTDIR}/load_arm_select_check.ll" -o check.s
  $ cc -w selects.s check.s -o check
  $ ./check
