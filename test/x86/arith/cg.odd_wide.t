Nonstandard two-word integer arithmetic, casts, loop values and call boundaries.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_wide.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_wide_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --reparse-after=all "${TESTDIR}/odd_wide.ll" > reparsed.s
  $ cmp wide.s reparsed.s
