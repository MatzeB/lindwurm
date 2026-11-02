  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/shift_flags.ll" -o shift.s
  $ cg_test.py "${TESTDIR}/shift_flags_check.ll" -o check.s
  $ cc -w shift.s check.s -o check
  $ ./check
