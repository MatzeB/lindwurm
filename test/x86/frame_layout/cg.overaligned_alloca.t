Allocas aligned beyond 16 bytes, static ones and variable-length arrays, get
addresses with that alignment and keep their contents.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/overaligned_alloca.ll -o aligned.s
  $ cg_test.py ${TESTDIR}/overaligned_alloca_check.ll -o check.s
  $ cc -w check.s aligned.s -o check
  $ ./check
