Byte and word division use the exact divisor width and return the quotient and
remainder as ordinary zero-extended integers. Odd-width and signed controls
keep the existing promotion.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/narrow_unsigned_divide.ll -o division.s
  $ cg_test.py ${TESTDIR}/narrow_unsigned_divide_check.ll -o check.s
  $ cc -w division.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/narrow_unsigned_divide.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
