Compares and selects of vectors of an odd lane count (odd_masks_asm.mi),
run on every pair of lane values against a scalar select. The x86-64-v2
and -v3 functions run where the CPU has SSE4.1 and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_masks_lanes.ll -o lanes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_masks_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check avx2
  > elif grep -qw sse4_1 /proc/cpuinfo; then
  >   ./check sse41
  > else
  >   ./check
  > fi
