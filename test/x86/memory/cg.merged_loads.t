  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/merged_loads.ll" -o merged.s
  $ cg_test.py "${TESTDIR}/merged_loads_check.ll" -o check.s
  $ cc -w merged.s check.s -o check
  $ ./check
