A volatile copy uses ordered byte accesses for constant and dynamic lengths.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/volatile_copy.ll -o copy.s
  $ grep -c 'rep;movsb' copy.s
  2
  $ cc -w copy.s -o copy
  $ ./copy
