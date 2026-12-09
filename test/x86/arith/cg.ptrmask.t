Constant pointer masks use the same immediate forms as integer AND.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/ptrmask.ll" -o check.s
  $ grep -Ec 'andq[[:space:]]+\$-64,' check.s
  1
  $ grep -Ec 'andq[[:space:]]+%' check.s
  1
  $ cc -w check.s -o check
  $ ./check
