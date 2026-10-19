I128 runtime division and conversions, with fixed bit-exact expectations.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_runtime.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_runtime_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --serial-state --check-regalloc "${TESTDIR}/wide_runtime.ll" > serial.s
  $ cc -w serial.s check.s -o serial
  $ ./serial
  $ cg_test.py --reparse-after=all "${TESTDIR}/wide_runtime.ll" > reparsed.s
  $ cmp wide.s reparsed.s
