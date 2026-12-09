AVX-512 compress and expand, in registers and memory, under masks from
integers, compares and constants, against scalar loops; llc's code runs the
same checks.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512_vbmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o compress.s ${TESTDIR}/compress_expand.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/compress_expand_check.ll &&
  >   cc -w compress.s check.s -o check &&
  >   ./check &&
  >   llc -O3 -relocation-model=pic ${TESTDIR}/compress_expand.ll -o oracle.s &&
  >   cc -w oracle.s check.s -o oracle &&
  >   ./oracle || echo "$? failed"
  > fi
