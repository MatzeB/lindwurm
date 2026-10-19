Every two-word integer width ends immediately before a protected page.
Bytewise checks also catch writes before the object and incorrect padding masks.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_memory.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_memory_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --serial-state --check-regalloc "${TESTDIR}/wide_memory.ll" > serial.s
  $ cc -w serial.s check.s -o serial
  $ ./serial
  $ cg_test.py --reparse-after=all "${TESTDIR}/wide_memory.ll" > reparsed.s
  $ cmp wide.s reparsed.s

Atomic wide accesses must remain indivisible.

  $ cg_test.py --run-pass=lower_wide_integers "${TESTDIR}/odd_wide_atomic.mi" 2>&1 | tail -1
  ValueError: Atomic i96 accesses require atomic wide-integer lowering
