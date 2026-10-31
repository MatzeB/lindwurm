  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/call_kinds.ll" -o calls.s
  $ cg_test.py "${TESTDIR}/call_kinds_check.ll" -o check.s
  $ cc -w -no-pie calls.s check.s -o check
  $ ./check
