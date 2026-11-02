  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/packed_compare_load.ll" -o cmp.s
  $ cg_test.py "${TESTDIR}/packed_compare_load_check.ll" -o check.s
  $ cc -w cmp.s check.s -o check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then ./check; fi
