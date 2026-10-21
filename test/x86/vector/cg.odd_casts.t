Truncations and extensions of vectors of odd lane counts (odd_casts_asm.mi),
run on pseudo-random lanes against scalar conversions, each vector right in
front of a page without access. The x86-64-v3 functions run where the CPU
has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_casts_lanes.ll -o lanes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_casts_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check avx2
  > else
  >   ./check
  > fi
