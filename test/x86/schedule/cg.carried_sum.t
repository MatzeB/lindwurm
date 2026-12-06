Keep the sum of the two independent inputs off the accumulator chain.
The inputs cross different boundaries: an asm result and a narrow load.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/carried_sum.ll -o sum.s
  $ cg_test.py ${TESTDIR}/carried_sum_check.ll -o check.s
  $ cc -w sum.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/carried_sum.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
