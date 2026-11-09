Loops with a second entry in the middle, as bzip2's decoder has them: every
function computes what llc's code does (resume_join.mi).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/resume_join.ll -o join.s
  $ cg_test.py ${TESTDIR}/resume_join_check.ll -o check.s
  $ cc -w join.s check.s -o check
  $ ./check

With the back-edge copy priced only by the joins that reach the back edge:

  $ cg_test.py --regalloc-experiment=join-slot-reach --check-regalloc ${TESTDIR}/resume_join.ll -o reach.s
  $ cc -w reach.s check.s -o check_reach
  $ ./check_reach

With arguments the loop does not read kept in memory at the join:

  $ cg_test.py --regalloc-experiment=join-memory-home --check-regalloc ${TESTDIR}/resume_join.ll -o home.s
  $ cc -w home.s check.s -o check_home
  $ ./check_home
