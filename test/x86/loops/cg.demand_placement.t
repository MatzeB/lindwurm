Compile both placement modes through the complete pipeline and exercise all
branch choices, merged definitions, and several loop trip counts.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --demand-placement -o demand.s ${TESTDIR}/demand_placement.ll
  $ cg_test.py -o baseline.s ${TESTDIR}/demand_placement.ll
  $ cg_test.py --no-demand-placement -o disabled.s ${TESTDIR}/demand_placement.ll
  $ cmp baseline.s disabled.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o demand demand.s ${TESTDIR}/demand_placement.c && ./demand &&
  >   cc -o baseline baseline.s ${TESTDIR}/demand_placement.c && ./baseline
  > fi
