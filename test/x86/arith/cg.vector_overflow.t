The vector forms of llvm.{u,s}{add,sub,mul}.with.overflow, of byte to qword
lanes, against precomputed lanes and flags; the functions for AVX2 where the
CPU has it.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/vector_overflow.ll" > overflow.s
  $ cg_test.py "${TESTDIR}/vector_overflow_check.ll" > check.s
  $ cc -w overflow.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check avx2; else ./check; fi
