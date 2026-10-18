Native check: widen_check.ll runs the extensions of widen.ll, which widen
lanes two, four and eight times from loads and from computed vectors, at
AVX2, SSE4.1 and SSE2, and GSM's dot product of words summed as longs, and
compares every lane with a scalar extension. A failed check prints its
number, and the exit status counts the failures. The assembly is
widen_asm.mi, the legalization widen_legalize.mi; the check runs on x86-64
Linux with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/widen_check.ll &&
  >   cg_test.py -o widen.s ${TESTDIR}/widen.ll &&
  >   cc -w -o widen widen.s check.s &&
  >   ./widen || echo "$? failed"
  > fi
