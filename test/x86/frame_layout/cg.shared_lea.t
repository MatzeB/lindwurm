Shared base/index addresses preserve unaligned accesses, negative indices,
wrapped arithmetic, and every byte outside the stores against an LLVM IR oracle.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/shared_lea.ll -o shared.s
  $ cg_test.py ${TESTDIR}/shared_lea_check.ll -o check.s
  $ cc -w check.s shared.s -o check
  $ ./check
