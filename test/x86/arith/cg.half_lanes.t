`half` and `bfloat` lanes moved, selected and computed with through their bits
and `float`: each function of half_lanes.ll against the result llc computes.
The assembly is half_lanes_asm.mi. Runs where the CPU has F16C and AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/half_lanes.ll -o half.s
  $ cg_test.py --check-regalloc ${TESTDIR}/half_lanes_check.ll -o check.s
  $ cc -w half.s check.s -lm -o half
  $ if grep -qw f16c /proc/cpuinfo && grep -qw avx2 /proc/cpuinfo; then ./half; fi
