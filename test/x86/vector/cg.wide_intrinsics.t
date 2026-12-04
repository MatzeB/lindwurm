Check every half of the 512-bit PCLMUL and ternary logic operations.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_intrinsics.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/wide_intrinsics_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ if grep -qw avx512f /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw vpclmulqdq /proc/cpuinfo; then ./check; fi
