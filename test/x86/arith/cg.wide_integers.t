Wide integer arithmetic, word boundaries, control flow and the SysV ABI.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_integers.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_integers_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --reparse-after=all "${TESTDIR}/wide_integers.ll" > reparsed.s
  $ cmp wide.s reparsed.s

Atomic accesses must remain indivisible.

  $ cg_test.py --run-pass=lower_wide_integers "${TESTDIR}/wide_atomic.mi" 2>&1 | tail -1
  ValueError: Atomic i128 accesses require atomic wide-integer lowering
