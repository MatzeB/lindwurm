  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/cold_loop_arms.ll" -o loop.s
  $ cg_test.py --check-regalloc "${TESTDIR}/cold_loop_arms_check.ll" -o check.s
  $ cc -w loop.s check.s -o check
  $ if grep -qw avx /proc/cpuinfo; then ./check; fi
