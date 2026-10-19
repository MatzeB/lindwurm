Shared scalar quotients and remainders retain both values through allocation.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/divrem_shared.ll" > divrem.s
  $ cg_test.py --check-regalloc "${TESTDIR}/divrem_shared_check.ll" > check.s
  $ cc -w divrem.s check.s -o check
  $ ./check
  $ cg_test.py --serial-state --check-regalloc "${TESTDIR}/divrem_shared.ll" > serial.s
  $ cc -w serial.s check.s -o serial
  $ ./serial
