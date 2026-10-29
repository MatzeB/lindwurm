AVX2 conversion planning scalarizes unsupported i128 lanes before narrowing.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/trunc_wide_lanes.ll" > lanes.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/trunc_wide_lanes_check.ll" > check.s &&
  >   cc -w lanes.s check.s -o check && ./check || echo "$? failed"
  > fi
