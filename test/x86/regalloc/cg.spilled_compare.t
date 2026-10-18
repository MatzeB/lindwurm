A comparison whose left operand spills across a call commutes into the
memory form, preserving all signed/unsigned and equality flag consumers.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/spilled_compare.ll -o compare.s
  $ cg_test.py ${TESTDIR}/spilled_compare_check.ll -o check.s
  $ cc -w check.s compare.s -o check
  $ ./check
