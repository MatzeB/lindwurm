A comparison whose left operand spills across a call commutes into the
memory form, preserving all signed/unsigned and equality flag consumers.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/spilled_compare.ll -o compare.s
  $ clang -O2 ${TESTDIR}/spilled_compare_check.c compare.s -o check
  $ ./check
