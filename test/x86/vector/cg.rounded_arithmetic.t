AVX-512 arithmetic and conversions with a rounding of their own, multishift,
52-bit products and conflicts, checked against exact results.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -w avx512ifma /proc/cpuinfo | grep -w avx512cd | grep -qw avx512_vbmi; then
  >   cg_test.py --check-regalloc "${TESTDIR}/rounded_arithmetic.ll" -o ours.s &&
  >   cg_test.py "${TESTDIR}/rounded_arithmetic_check.ll" -o check.s &&
  >   cc -w check.s ours.s -o check && ./check || echo "$? failed"
  > fi
