Compare both positions of a relocated address and an ordinary integer lane.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py "${TESTDIR}/vector_relocation.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/vector_relocation_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
