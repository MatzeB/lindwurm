  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/fp80_bitcast.ll" > code.s
  $ cg_test.py --check-regalloc "$TESTDIR/fp80_bitcast_check.ll" > check.s
  $ cc -w code.s check.s -o check
  $ ./check
  fp80 bitcast ok
