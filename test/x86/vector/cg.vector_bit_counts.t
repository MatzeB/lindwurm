Native check: vector_bit_counts_check.ll runs the vector ctpop, ctlz and
cttz functions of vector_bit_counts.ll (SSE2), vector_bit_counts_ssse3.ll
and vector_bit_counts_avx2.ll on byte patterns and compares each lane with
its bits counted one at a time. A failed check puts the function's name,
and the exit status counts the failures. The assembly is the three
*_asm.mi; the check runs on x86-64 Linux with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/vector_bit_counts_check.ll &&
  >   cg_test.py -o sse2.s ${TESTDIR}/vector_bit_counts.ll &&
  >   cg_test.py -o ssse3.s ${TESTDIR}/vector_bit_counts_ssse3.ll &&
  >   cg_test.py -o avx2.s ${TESTDIR}/vector_bit_counts_avx2.ll &&
  >   cc -w -o bit_counts check.s sse2.s ssse3.s avx2.s &&
  >   ./bit_counts || echo "$? failed"
  > fi
