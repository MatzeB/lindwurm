  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/volatile_fadd.ll" -o add.s
  $ cg_test.py "${TESTDIR}/volatile_fadd_check.ll" -o check.s
  $ cc -w add.s check.s -o check
  $ ./check
