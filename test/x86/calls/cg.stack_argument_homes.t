Arguments on the stack with --x86-stack-argument-homes: each is loaded from
its incoming slot where it is needed and recreated from there after calls
(stack_argument_homes.ll). The checker calls the functions with known
results, and its @clobber overwrites the registers between. The assembly is
stack_argument_homes_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc --x86-stack-argument-homes ${TESTDIR}/stack_argument_homes.ll -o homes.s
  $ cg_test.py --x86-stack-argument-homes ${TESTDIR}/stack_argument_homes_check.ll -o check.s
  $ cc -w check.s homes.s -o check
  $ ./check
