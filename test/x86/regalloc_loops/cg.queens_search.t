Two recursive N-queens searches whose loops call themselves on a rare path
find the first placement of eight queens and count the solutions for eight
and six.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/queens_search.ll" -o search.s
  $ cg_test.py "${TESTDIR}/queens_search_check.ll" -o check.s
  $ cc -w search.s check.s -o check
  $ ./check
