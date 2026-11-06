Vectors a loop leaves with, and sums a loop carries as lanes or as vectors
(loop_lanes.mi), compute what llc's code computes.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/loop_lanes.ll -o lanes.s
  $ cg_test.py ${TESTDIR}/loop_lanes_check.ll -o check.s
  $ cc -w lanes.s check.s -lm -o check
  $ ./check
