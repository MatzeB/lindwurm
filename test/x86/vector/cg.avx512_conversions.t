Native check: avx512_conversions_check.ll runs the masked AVX-512
conversions and approximate reciprocals of avx512_conversions.ll against
generic conversions, floor and fdiv. A failed check prints its name and
lane; the exit status counts the failures. The assembly is
avx512_conversions_asm.mi; the check runs on x86-64 Linux with AVX-512 F,
DQ and VL.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/avx512_conversions_check.ll &&
  >   cg_test.py -o tested.s ${TESTDIR}/avx512_conversions.ll &&
  >   cc -w -o tested tested.s check.s &&
  >   ./tested || echo "$? failed"
  > fi
