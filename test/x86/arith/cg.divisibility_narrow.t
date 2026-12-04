  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/divisibility_narrow.ll" -o div.s
  $ cg_test.py "${TESTDIR}/divisibility_narrow_check.ll" -o check.s
  $ cc -w div.s check.s -o check
  $ ./check
