Blocks that no path from the entry reaches leave with their edges into
blocks that stay, from a phi input to a landing pad, before anything
needs branch probabilities or allocates them. A label whose block is gone
is still defined.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/unreachable_blocks.ll -o unreachable.s
  $ cg_test.py ${TESTDIR}/unreachable_blocks_check.ll -o check.s
  $ cc -w check.s unreachable.s -o check
  $ ./check

Both edges of a conditional branch into one block pass their own values.

  $ cg_test.py --check-regalloc ${TESTDIR}/duplicate_targets.ll -o duplicate.s
  $ cg_test.py ${TESTDIR}/duplicate_targets_check.ll -o duplicate_check.s
  $ cc -w duplicate_check.s duplicate.s -o duplicate_check
  $ ./duplicate_check
