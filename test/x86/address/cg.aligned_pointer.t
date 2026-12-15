  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/aligned_pointer.ll" -o aligned.s
  $ cg_test.py "${TESTDIR}/aligned_pointer_check.ll" -o check.s
  $ cc -w aligned.s check.s -o check
  $ ./check
