Volatile aggregate stores write each field and leave padding intact.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/volatile_aggregate.ll" -o check.s
  $ cc -w check.s -o check
  $ ./check
