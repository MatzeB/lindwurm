  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/flags_across_edge.ll" -o compare.s
  $ cg_test.py "${TESTDIR}/flags_across_edge_check.ll" -o check.s
  $ cc -w compare.s check.s -o check
  $ ./check
