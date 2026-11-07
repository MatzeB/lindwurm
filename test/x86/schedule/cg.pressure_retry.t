  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ PYTHONHASHSEED=1 cg_test.py --check-regalloc "${TESTDIR}/pressure_retry.ll" -o one.s
  $ PYTHONHASHSEED=97 cg_test.py --check-regalloc "${TESTDIR}/pressure_retry.ll" -o two.s
  $ cmp one.s two.s
  $ cg_test.py "${TESTDIR}/pressure_retry_check.ll" -o check.s
  $ cc -w one.s check.s -o check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then ./check; fi
