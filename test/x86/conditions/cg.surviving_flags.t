  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/surviving_flags.ll" -o search.s
  $ cg_test.py "${TESTDIR}/surviving_flags_check.ll" -o check.s
  $ cc -w search.s check.s -o check
  $ ./check
