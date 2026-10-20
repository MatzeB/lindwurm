Whole-vector zero tests select ptest with SSE4.1 (zero_tests_asm.mi); run
them against byte loops. The AVX2 functions run where the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/zero_tests.ll -o tests.s
  $ cg_test.py --check-regalloc ${TESTDIR}/zero_tests_check.ll -o check.s
  $ cc -w tests.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check avx2; else ./check; fi
