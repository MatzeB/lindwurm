  $ export PATH="$TESTDIR/../../..:$PATH"
  $ cg_test.py "$TESTDIR/range_command_switch.ll" -o dispatch.s
  $ cg_test.py "$TESTDIR/range_command_switch_check.ll" -o check.s
  $ cc -w dispatch.s check.s -o check
  $ ./check
