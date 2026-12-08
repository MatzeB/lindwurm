SSE and AVX target intrinsics that are one instruction
(x86/isel/simd_intrinsics.py) and the AVX2 gathers
(x86/isel/gather_intrinsics.py), in their SSE, VEX and YMM forms, against
the results of llc's code for the same module. Those that need AVX or AVX2
run where the CPU has AVX2.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/simd_intrinsics.ll" > intrinsics.s
  $ cg_test.py "${TESTDIR}/simd_intrinsics_check.ll" > check.s
  $ cc -w intrinsics.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check avx2; else ./check; fi
