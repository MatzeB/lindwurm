Odd overflow widths report loss at the requested width and at the carrier.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_width_overflow.ll" -o overflow.s
  $ cc -w overflow.s -o overflow
  $ ./overflow
