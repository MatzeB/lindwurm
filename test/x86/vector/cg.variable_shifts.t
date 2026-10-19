Runtime scalar and lane counts preserve all defined shifts against scalar IR
references. Cover SSE2, AVX1 splitting, AVX2 and AVX-512VL/BW where available.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/variable_shifts.ll -o shifts.s
  $ cg_test.py --check-regalloc ${TESTDIR}/variable_shifts_check.ll -o check.s
  $ cc -w shifts.s check.s -o check
  $ ./check 0
  $ if grep -qw avx /proc/cpuinfo; then ./check 1; fi
  $ if grep -qw avx2 /proc/cpuinfo; then ./check 2; fi
  $ if grep -qw avx512vl /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo; then ./check 3; fi
