Execute qword products whose factors known bits bound to dwords, selected
as one pmuludq or pmuldq, against scalar products, the extremes included,
on SSE2, SSE4.1 and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/multiply_bounds_check.ll -o check.s
  $ for features in '+sse2' '+sse4.1' '+avx2'; do
  >   case "$features" in
  >     *avx2*) grep -qw avx2 /proc/cpuinfo || continue ;;
  >     *sse4.1*) grep -qw sse4_1 /proc/cpuinfo || continue ;;
  >   esac
  >   sed "s/\"+avx2\"/\"$features\"/" ${TESTDIR}/multiply_bounds.ll > input.ll
  >   cg_test.py input.ll -o output.s || exit 1
  >   cc -w check.s output.s -o check || exit 1
  >   ./check || exit 1
  > done
