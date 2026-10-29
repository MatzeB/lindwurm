  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/scalar_pool_calls.ll" -o pool.s
  $ cg_test.py --check-regalloc "${TESTDIR}/scalar_pool_calls_check.ll" -o check.s
  $ cc -w pool.s check.s -o check
  $ if grep -qw avx /proc/cpuinfo; then ./check; fi
