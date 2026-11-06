Lanes a shift and a truncation take from a vector cast to an integer, for
double, float and integer lanes of vectors that are split (n-body under full
LTO).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/bitcast_float_lanes.ll -o lanes.s
  $ cg_test.py ${TESTDIR}/bitcast_float_lanes_check.ll -o check.s
  $ cc -w lanes.s check.s -o check
  $ ./check
