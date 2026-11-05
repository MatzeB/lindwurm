Cross-precision FP predicates preserve selected value bits in either bank width.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/cross_fp_select.ll -o select.s
  >   cg_test.py --check-regalloc ${TESTDIR}/cross_fp_select_check.ll -o check.s
  >   cc -w select.s check.s -o check
  >   ./check
  > fi
