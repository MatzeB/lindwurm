Four-step signed maximum reductions agree with an ordered scalar loop,
including wraparound, ties, empty groups and aliases. The old accumulator
also remains live in a second variant.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/max_join.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/max_join_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
