Indirect tail dispatch preserves arguments, callee-save registers, observed
callee stack depth and the load before an aliasing store. Outgoing stack
arguments, notail, disabled tails and frame-local arguments remain calls.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_tail.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_tail_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check values-only
