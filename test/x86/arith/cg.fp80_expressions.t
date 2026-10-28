Extended expression chains preserve precision, exponent range, negative zero,
NaN comparisons, and values across calls and block-argument boundaries. Deep
trees must split before overflowing the x87 stack. Repeated calls expose leaks.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc --reparse-after=x86_select_instructions ${TESTDIR}/fp80_expressions.ll -o expressions.s
  $ cg_test.py ${TESTDIR}/fp80_expressions_check.ll -o check.s
  $ cc -w expressions.s check.s -o check
  $ if grep -qw pni /proc/cpuinfo; then ./check; fi
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_expressions.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw pni /proc/cpuinfo; then ./oracle; fi
