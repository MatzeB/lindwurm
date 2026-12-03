  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/inline_asm_folly.ll" > code.s
  $ cg_test.py --check-regalloc "$TESTDIR/inline_asm_folly_check.ll" > check.s
  $ cc -w code.s check.s -o check
  $ ./check
  inline asm ok
