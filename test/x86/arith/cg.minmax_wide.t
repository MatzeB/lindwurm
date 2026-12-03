Integer min/max wider than a register, against values whose order the high
or only the low half decides.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/minmax_wide.ll" > minmax.s
  $ cg_test.py --check-regalloc "${TESTDIR}/minmax_wide_check.ll" > check.s
  $ cc -w minmax.s check.s -o check
  $ ./check
