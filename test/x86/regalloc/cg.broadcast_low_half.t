Scalar FMAs reading the low element of broadcasts that vector FMAs read
too (broadcast_low_half.ll), run against exact results, on CPUs with AVX2
and FMA.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o mix.s ${TESTDIR}/broadcast_low_half.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/broadcast_low_half_check.ll &&
  >   cc -w -o check mix.s check.s &&
  >   ./check || echo "$? failed"
  > fi
