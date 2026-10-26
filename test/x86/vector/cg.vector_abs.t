Execute lane-wise llvm.abs on qwords and on dwords against a scalar
reference, the extremes included, for each way selection takes: the sign
from the high dwords (SSE2), a blend of the negation (SSE4.1, AVX, AVX2 in
YMM registers), pabsd (SSSE3) and vpabsq (AVX-512 with VL).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/vector_abs_check.ll -o check.s
  $ for features in '+sse2' '+ssse3' '+sse4.1' '+avx' '+sse4.2,+avx2' '+avx512f,+avx512vl'; do
  >   case "$features" in
  >     *avx512vl*) grep -qw avx512vl /proc/cpuinfo || continue ;;
  >     *avx2*) grep -qw avx2 /proc/cpuinfo || continue ;;
  >     *avx*) grep -qw avx /proc/cpuinfo || continue ;;
  >     *sse4.1*) grep -qw sse4_1 /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/+sse4.2,+avx2/$features/" ${TESTDIR}/vector_abs.ll > input.ll
  >   cg_test.py input.ll -o output.s || exit 1
  >   cc -w check.s output.s -o check || exit 1
  >   ./check || exit 1
  > done
