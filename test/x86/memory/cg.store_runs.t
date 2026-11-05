Runs of constant stores merged in address order keep every byte they
write, and the stores that must stay apart keep their order.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/store_runs.ll" -o runs.s
  $ cg_test.py "${TESTDIR}/store_runs_check.ll" -o check.s
  $ cc -w runs.s check.s -o check
  $ ./check
