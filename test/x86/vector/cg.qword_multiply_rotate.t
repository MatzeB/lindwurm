Check 64-bit lane multiplies, rotates and constant funnel shifts against
committed answers, on CPUs with AVX-512DQ and VL.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o vectors.s ${TESTDIR}/qword_multiply_rotate.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/qword_multiply_rotate_check.ll &&
  >   cc -w -o check vectors.s check.s &&
  >   ./check || echo "$? failed"
  > fi
