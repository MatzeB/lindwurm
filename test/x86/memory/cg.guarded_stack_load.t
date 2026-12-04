  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/guarded_stack_load.ll" -o subject.s
  $ cg_test.py "${TESTDIR}/guarded_stack_load_check.ll" -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
