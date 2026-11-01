Immutable dispatch reads fold into the memory jump; shared, volatile and
ordered reads retain their values and ordering. Both targets are exercised.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirectbr_memory.ll -o dispatch.s
  $ cg_test.py ${TESTDIR}/indirectbr_memory_check.ll -o check.s
  $ cc -w dispatch.s check.s -o check
  $ ./check
