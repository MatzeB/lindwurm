Merged indirectbrs do not carry an invoke's result onto the landing pad's
paths; every pass result verifies.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --verify-each ${TESTDIR}/indirectbr_invoke.ll -o /dev/null
