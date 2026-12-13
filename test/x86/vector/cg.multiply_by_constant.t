Products by constants that are a shift and an add or subtract
(multiply_by_constant_asm.mi has the instructions) against scalar ones.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/multiply_by_constant.ll -o products.s
  $ cg_test.py --check-regalloc ${TESTDIR}/multiply_by_constant_check.ll -o check.s
  $ cc -w products.s check.s -o check
  $ if grep -qw avx512vl /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo; then
  >   ./check
  > fi
