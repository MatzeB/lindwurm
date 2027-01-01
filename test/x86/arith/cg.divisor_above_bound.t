A division or remainder by a constant above every dividend the bound admits
is 0 or the dividend, without a magic number: that of a bound below d - 1 was
wrong, and no shift of one is bounded by the register's width. The checker
recomputes every function by divisors loaded from memory.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/divisor_above_bound.ll -o division.s
  $ cg_test.py ${TESTDIR}/divisor_above_bound_check.ll -o check.s
  $ cc -w division.s check.s -o check
  $ ./check
