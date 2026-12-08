  $ PATH=${TESTDIR}/../../..:$PATH
  $ llvm-as ${TESTDIR}/fp80_rounding.ll -o /dev/null
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_rounding.ll -o round.s
  $ grep -E 'callq|jmp' round.s | sed 's/^[[:space:]]*//'
  callq	ceill@PLT
  callq	floorl@PLT
  callq	nearbyintl@PLT
  callq	rintl@PLT
  callq	roundevenl@PLT
  callq	truncl@PLT
  callq	roundl@PLT
