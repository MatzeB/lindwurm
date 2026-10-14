Keep: CLI default and explicit disabling must produce identical assembly.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o baseline.s ${TESTDIR}/demand_placement.ll
  $ cg_test.py --no-demand-placement -o disabled.s ${TESTDIR}/demand_placement.ll
  $ cmp baseline.s disabled.s
