  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/divisibility.ll" -o div.s
  $ cg_test.py "${TESTDIR}/divisibility_check.ll" -o check.s
  $ cc -w div.s check.s -o check
  $ ./check
