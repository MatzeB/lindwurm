Run the foundation-only fold and check the output of all four 128-bit lanes.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/zmm_foundation.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/zmm_foundation_check.ll" -o check.s
  $ llc -O3 -relocation-model=pic "${TESTDIR}/zmm_foundation.ll" -o oracle.s
  $ cc -w implementation.s check.s -o check
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512f /proc/cpuinfo && grep -qw vpclmulqdq /proc/cpuinfo; then ./check && ./oracle; fi
