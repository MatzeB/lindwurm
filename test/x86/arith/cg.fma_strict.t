llvm.fma rounds once: x * x - round(x * x) is not zero, from the C
library's fma() and fmaf() without FMA3, scalar and lane by lane, and from
vfmadd with it, where the CPU has FMA3.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/fma_strict.ll" > fma.s
  $ cg_test.py "${TESTDIR}/fma_strict_check.ll" > check.s
  $ cc -w fma.s check.s -o check -lm
  $ if grep -qw fma /proc/cpuinfo; then ./check fma; else ./check; fi
