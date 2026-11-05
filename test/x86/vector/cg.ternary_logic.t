Compare packed Boolean truth tables with independent scalar operations,
including all eight input-bit combinations across each dword, on XMM,
YMM, and split wide vectors. The assembly capture covers feature gates,
shared intermediates and live inputs that must not donate a tied register.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/ternary_logic.ll --check-regalloc -o logic.s
  $ cg_test.py ${TESTDIR}/ternary_logic_check.ll --check-regalloc -o check.s
  $ cc -w logic.s check.s -o check
  $ if grep -qw avx512vl /proc/cpuinfo; then ./check; fi
