Nonstandard two-word integer arithmetic, casts, loop values and call boundaries.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_wide.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_wide_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --reparse-after=all "${TESTDIR}/odd_wide.ll" > reparsed.s
  $ cmp wide.s reparsed.s

An odd-width load must not silently become a sixteen-byte access.

  $ cg_test.py --run-pass=lower_wide_integers "${TESTDIR}/odd_wide_memory.mi" 2>&1 | tail -1
  ValueError: Memory legalization for i96 is not implemented
