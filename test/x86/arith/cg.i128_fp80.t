Conversions between i128 and x86_fp80 by the runtime, with bit-exact results.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/i128_fp80.ll" > convert.s
  $ cg_test.py --check-regalloc "${TESTDIR}/i128_fp80_check.ll" > check.s
  $ cc -w convert.s check.s -o check
  $ ./check
