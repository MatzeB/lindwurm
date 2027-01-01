Bit n of x spelled `trunc (x >> n) to i1` with a variable n, as a value, a
branch, a select, a zero extension and behind a freeze, for every bit of
8- to 64-bit x, against an oracle by division.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/shifted_bit.ll" -o tested.s
  $ cg_test.py --check-regalloc "${TESTDIR}/shifted_bit_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o checker
  $ ./checker
