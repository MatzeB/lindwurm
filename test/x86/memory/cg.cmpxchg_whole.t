Check the old bits and success flag of a whole i128 cmpxchg result, directly
and across a merge of differently ordered exchanges.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/cmpxchg_whole.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/cmpxchg_whole_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ if grep -qw cx16 /proc/cpuinfo; then ./check; fi
