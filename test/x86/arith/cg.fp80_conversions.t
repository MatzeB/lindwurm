Extended-precision integer conversions truncate in every ambient rounding mode,
preserve the mode, and keep signed and unsigned boundary values intact. Both
SSE3 fisttp selection and the baseline control-word fallback are exercised.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_conversions.ll -o conversions.s
  $ cg_test.py ${TESTDIR}/fp80_conversions_check.ll -o check.s
  $ cc -w conversions.s check.s -o check
  $ if grep -qw pni /proc/cpuinfo; then ./check; fi
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_conversions.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw pni /proc/cpuinfo; then ./oracle; fi
