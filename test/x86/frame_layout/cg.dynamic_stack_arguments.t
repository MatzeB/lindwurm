Calls with stack arguments in functions with variable-length arrays pass them
in an area of their own below the arrays, which keep their contents.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/dynamic_stack_arguments.ll -o arguments.s
  $ cg_test.py ${TESTDIR}/dynamic_stack_arguments_check.ll -o check.s
  $ cc -w check.s arguments.s -o check
  $ ./check
