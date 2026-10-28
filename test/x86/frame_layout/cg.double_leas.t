  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/double_leas.ll" -o double.s
  $ cg_test.py "${TESTDIR}/double_leas_check.ll" -o check.s
  $ cc -w double.s check.s -o check
  $ ./check
