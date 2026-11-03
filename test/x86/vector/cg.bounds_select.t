Compare/select/bounds chains against scalar results, including NaNs, integer
extremes and disabled gates. Wide and SSE4.2 variants run on AVX2 hosts.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/bounds_select_lanes.ll -o lanes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/bounds_select_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then ./check avx2; else ./check; fi
