Unsigned conversion boundaries, including unsigned upper halves and rounding.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx512vl /proc/cpuinfo && grep -qw avx512f /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/packed_unsigned_conv.ll -o conversions.s
  >   cg_test.py --check-regalloc ${TESTDIR}/packed_unsigned_conv_check.ll -o check.s
  >   cc -w conversions.s check.s -o check
  >   ./check
  > fi
