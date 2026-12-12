Native check: half_conversions_check.ll converts every half bit pattern to
float with the runtime library's calls and with F16C, back again, rounds floats
around every halfway point both ways, compares pairs of halves, converts
vectors of them and computes with them, all through half_conversions.ll. A failed check prints its
name and value; the exit status counts the failures. The assembly is
half_conversions_asm.mi; the check runs on x86-64 Linux with F16C and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw f16c /proc/cpuinfo && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/half_conversions_check.ll &&
  >   cg_test.py -o half.s ${TESTDIR}/half_conversions.ll &&
  >   cc -w -o half half.s check.s &&
  >   ./half || echo "$? failed"
  > fi
