  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/vzeroupper_joins.ll" -o join.s
  $ cg_test.py "${TESTDIR}/vzeroupper_joins_check.ll" -o check.s
  $ cc -w join.s check.s -o check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then ./check; fi
