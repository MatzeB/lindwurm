Lifetime boundaries do not allocate a physical frame on the early path.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/lifetime_shrinkwrap.ll -o frame.s
  $ cg_test.py --check-regalloc ${TESTDIR}/lifetime_shrinkwrap_check.ll -o check.s
  $ cc -w frame.s check.s -o check
  $ ./check
