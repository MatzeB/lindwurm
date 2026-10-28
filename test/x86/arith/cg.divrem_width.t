Narrow and guarded division preserve full-width quotient and remainder.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc --reparse-after=x86_select_instructions ${TESTDIR}/divrem_width.ll -o width.s
  $ cg_test.py ${TESTDIR}/divrem_width_check.ll -o check.s
  $ cc -w width.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/divrem_width.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
