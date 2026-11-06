  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_lea.ll" -o narrow.s
  $ grep -c "lea" narrow.s
  4
  $ cg_test.py "${TESTDIR}/narrow_lea_check.ll" -o check.s
  $ cc -w narrow.s check.s -o check
  $ ./check
