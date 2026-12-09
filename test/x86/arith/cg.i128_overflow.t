Wide overflow calls produce a wrapping result and an independent overflow flag.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/i128_overflow.ll" -o check.s
  $ cc -w check.s -o check
  $ ./check
