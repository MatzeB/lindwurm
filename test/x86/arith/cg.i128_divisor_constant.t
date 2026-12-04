A division by a known nonzero constant remains unordered when lowered to a libcall.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/i128_divisor_constant.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/i128_divisor_constant_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
