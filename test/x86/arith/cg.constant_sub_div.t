  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_sub_div.ll" -o sub.s
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_sub_div_check.ll" -o check.s
  $ cc -w sub.s check.s -o check
  $ if grep -qw avx /proc/cpuinfo; then ./check; fi
