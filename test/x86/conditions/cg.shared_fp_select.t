Shared FP comparisons feed two independent selects, an exact min pattern,
and an integer observer. Preserve arm bits for NaNs and signed zeros.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if rg -q '\bavx\b' /proc/cpuinfo; then
  >   cg_test.py ${TESTDIR}/shared_fp_select.ll -o shared.s || exit 1
  >   cg_test.py ${TESTDIR}/shared_fp_select_check.ll -o check.s || exit 1
  >   cc -w check.s shared.s -o check || exit 1
  >   ./check || exit 1
  > fi
