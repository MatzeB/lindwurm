Packed fp80 vectors use ten-byte lanes, including stores to the second lane.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_scalarized.ll -o lanes.s
  $ cc -w lanes.s -o lanes
  $ ./lanes
