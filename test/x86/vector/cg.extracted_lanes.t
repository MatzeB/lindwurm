Integer lanes of loaded vectors read by scalar loads (extracted_lanes_asm.mi),
run for the lane order and for a store behind the vector load, where the CPU
has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/extracted_lanes.ll -o lanes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/extracted_lanes_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check
  > fi
