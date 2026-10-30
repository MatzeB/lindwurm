Strength reduction ends the cycle of descriptions in CPython's import_star.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/recurrence_cycle.ll" -o cycle.s
  $ cg_test.py "${TESTDIR}/recurrence_cycle_check.ll" -o check.s
  $ cc -w cycle.s check.s -o check
  $ ./check
