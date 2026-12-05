AVX-512 scatter uses signed indices, ignores inactive addresses, and gives
overlapping lanes their specified store order.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc --reparse-after=x86_select_instructions -o masked.s ${TESTDIR}/masked_scatter_avx512.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/masked_scatter_avx512_check.ll &&
  >   cc -w masked.s check.s -o check &&
  >   ./check &&
  >   llc -O3 -relocation-model=pic ${TESTDIR}/masked_scatter_avx512.ll -o oracle.s &&
  >   cc -w oracle.s check.s -o oracle &&
  >   ./oracle || echo "$? failed"
  > fi
