Split vector loads that read only the lanes their users need
(dead_lanes_asm.mi), run against precomputed results. toffoli_v3 runs where
the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/dead_lanes.ll -o lanes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/dead_lanes_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw bmi2 /proc/cpuinfo; then
  >   ./check avx2
  > else
  >   ./check
  > fi
