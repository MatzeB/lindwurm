Check the fraction and exponent for a normal, a subnormal, and signed zero.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/frexp.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/frexp_check.ll" -o check.s
  $ cc -w implementation.s check.s -lm -o check
  $ ./check
