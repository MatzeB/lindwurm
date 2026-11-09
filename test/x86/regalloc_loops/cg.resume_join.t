Loops with a second entry in the middle, as bzip2's decoder has them: every
function computes what llc's code does (resume_join.mi).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/resume_join.ll -o join.s
  $ cg_test.py ${TESTDIR}/resume_join_check.ll -o check.s
  $ cc -w join.s check.s -o check
  $ ./check
