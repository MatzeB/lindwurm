  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/switch_merge.ll" > dispatch.s
  $ cg_test.py --check-regalloc "$TESTDIR/switch_merge_check.ll" > check.s
  $ cc -w -o check dispatch.s check.s
  $ ./check
  switch merge ok
