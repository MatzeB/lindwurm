512-bit PSHUFB and PACKUSWB, on ZMM registers and split into YMM halves,
against scalar loops; llc's code runs the same checks.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o simd.s ${TESTDIR}/zmm_simd.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/zmm_simd_check.ll &&
  >   cc -w simd.s check.s -o check &&
  >   ./check &&
  >   llc -O3 -relocation-model=pic ${TESTDIR}/zmm_simd.ll -o oracle.s &&
  >   cc -w oracle.s check.s -o oracle &&
  >   ./oracle || echo "$? failed"
  > fi
