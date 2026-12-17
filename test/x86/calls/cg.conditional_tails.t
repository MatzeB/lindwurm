Conditional tail jumps arrive at their callee, position independent and in an
executable without PIE (conditional_tails_asm.mi has the code).

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/conditional_tails_check.ll" -o check.s
  $ cg_test.py --check-regalloc "${TESTDIR}/conditional_tails.ll" -o pic.s
  $ cc -w pic.s check.s -o pic
  $ ./pic
  $ cg_test.py --relocation-model=static "${TESTDIR}/conditional_tails.ll" -o static.s
  $ cc -w -no-pie static.s check.s -o static
  $ ./static
