Inserts into split vectors and the shuffles of their pieces
(split_inserts_asm.mi), run against the lanes computed with scalars, where
the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/split_inserts.ll -o inserts.s
  $ cg_test.py --check-regalloc ${TESTDIR}/split_inserts_check.ll -o check.s
  $ cc -w inserts.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check; fi
