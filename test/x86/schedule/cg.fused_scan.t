  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/fused_scan.ll" -o scan.s
  $ cg_test.py "${TESTDIR}/fused_scan_check.ll" -o check.s
  $ cc -w scan.s check.s -o check
  $ ./check
