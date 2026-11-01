Stored sums preserve carry, including flag clobbers and ineligible accesses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/rmw_carry.ll -o rmw.s
  $ cg_test.py --check-regalloc ${TESTDIR}/rmw_carry_check.ll -o check.s
  $ cc -w rmw.s check.s -o check
  $ ./check
