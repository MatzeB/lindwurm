An undef mask keeps equal inputs; shared frozen masks remain correlated.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/bit_select_undef.ll" -o choose.s
  $ cg_test.py "${TESTDIR}/bit_select_undef_check.ll" -o check.s
  $ cc -w choose.s check.s -o check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw bmi1 /proc/cpuinfo; then ./check; fi
