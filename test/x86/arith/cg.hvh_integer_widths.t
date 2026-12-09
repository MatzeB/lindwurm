Unsigned products report high bits beyond the requested width, and funnel
counts are reduced modulo that width.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/hvh_integer_widths.ll -o widths.s
  $ cc -w widths.s -o widths
  $ ./widths
