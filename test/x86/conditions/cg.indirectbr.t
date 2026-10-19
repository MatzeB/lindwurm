Computed gotos land on the labels of blockaddress constants, in tables, in
code and in other functions; a label whose block went away stays defined.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirectbr.ll -o indirectbr.s
  $ cg_test.py ${TESTDIR}/indirectbr_check.ll -o check.s
  $ cc -w check.s indirectbr.s -o check
  $ ./check
