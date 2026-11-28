An extending load preserves the narrow path when zext nneg would be poison.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/extending_load_nneg.ll -o subject.s
  $ cc -w subject.s -o check
  $ ./check
