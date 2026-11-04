Loads fold into instructions on memory across disjoint stores, and the
stores that may write the loaded bytes keep the read before them.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/disjoint_folds.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/disjoint_folds_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
