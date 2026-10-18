Runtime scalar and lane counts preserve all defined shifts against scalar IR
references. Cover SSE2, AVX1 splitting, AVX2 and AVX-512VL/BW where available.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/variable_shifts.ll -o shifts.s
  $ cg_test.py --check-regalloc ${TESTDIR}/variable_shifts_check.ll -o check.s
  $ cc -w shifts.s check.s -o check
  $ ./check 0
  $ if rg -q '\bavx\b' /proc/cpuinfo; then ./check 1; fi
  $ if rg -q '\bavx2\b' /proc/cpuinfo; then ./check 2; fi
  $ if rg -q '\bavx512vl\b' /proc/cpuinfo && rg -q '\bavx512bw\b' /proc/cpuinfo; then ./check 3; fi
