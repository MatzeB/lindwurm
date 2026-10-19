Whole-object lifetime boundaries preserve values with either frame policy.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/lifetime_coloring_check.ll" > check.s
  $ cg_test.py --check-regalloc "${TESTDIR}/lifetime_coloring.ll" > colored.s
  $ cc -w colored.s check.s -o colored
  $ ./colored
  $ cg_test.py --no-stack-coloring --check-regalloc "${TESTDIR}/lifetime_coloring.ll" > separate.s
  $ cc -w separate.s check.s -o separate
  $ ./separate
