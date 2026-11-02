  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/carry_masks.ll" -o mask.s
  $ cg_test.py "${TESTDIR}/carry_masks_check.ll" -o check.s
  $ cc -w mask.s check.s -o check
  $ ./check
