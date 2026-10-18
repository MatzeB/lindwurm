Shared base/index addresses preserve unaligned accesses, negative indices,
wrapped arithmetic, and every byte outside the stores against a C oracle.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/shared_lea.ll -o shared.s
  $ clang -O2 ${TESTDIR}/shared_lea_check.c shared.s -o check
  $ ./check
