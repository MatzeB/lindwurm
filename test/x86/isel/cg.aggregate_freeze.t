Freeze a pair returned in registers before extracting both members.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/aggregate_freeze.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/aggregate_freeze_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
