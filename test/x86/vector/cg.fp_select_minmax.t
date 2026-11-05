Exact FP select/minmax operand order, including NaN payloads and signed zero.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/fp_select_minmax.ll -o minmax.s
  >   cg_test.py --check-regalloc ${TESTDIR}/fp_select_minmax_check.ll -o check.s
  >   cc -w minmax.s check.s -o check
  >   ./check
  > fi
