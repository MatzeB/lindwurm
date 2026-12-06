Adding or subtracting a divisibility test reads carry even with a large bound.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/counted_divisibility.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/counted_divisibility_check.ll" -o check.s
  $ llc -O3 "${TESTDIR}/counted_divisibility.ll" -o oracle.s
  $ cc -w actual.s check.s -o actual
  $ cc -w oracle.s check.s -o oracle
  $ ./actual
  $ ./oracle
