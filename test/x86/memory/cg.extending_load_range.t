A range excluding the source sign bit lets one load serve both extension kinds.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/extending_load_range.ll -o subject.s
  $ cc -w subject.s -o check
  $ ./check
