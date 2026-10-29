Target intrinsics that are one instruction, as hand-written SSE and AVX2
code calls them (OpenSSL's base64 encoder): pshufb, pmulhuw, pmulhw and
pblendvb in their SSE, VEX and YMM forms, against precomputed results. The
256-bit ones run where the CPU has AVX2.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/target_instructions.ll" > instructions.s
  $ cg_test.py "${TESTDIR}/target_instructions_check.ll" > check.s
  $ cc -w instructions.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check avx2; else ./check; fi
