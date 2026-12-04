Two scalarized vector arguments in a crowded loop sum across the low limb.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_lane_loop.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/wide_lane_loop_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
