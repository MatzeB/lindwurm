Indirect outputs, ties and early clobbers, immediate and register inputs,
and a branch all use one alternative number per asm.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/asm_columns.ll" -o columns.s
  $ cg_test.py "$TESTDIR/asm_columns_check.ll" -o check.s
  $ cc -w columns.s check.s -o check
  $ ./check
