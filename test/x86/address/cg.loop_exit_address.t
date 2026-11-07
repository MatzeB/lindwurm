Loop-exit pointers retain the slot used by the folded indexed load.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/loop_exit_address.ll -o addresses.s
  $ cg_test.py --check-regalloc ${TESTDIR}/loop_exit_address_check.ll -o check.s
  $ cc -w addresses.s check.s -o check
  $ ./check
