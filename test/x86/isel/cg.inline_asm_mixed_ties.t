A tied input can read the whole register even when the output is narrower.
The input of a wider named or class output is extended before the asm.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_mixed_ties.ll" -o mixed.s
  $ cc -w mixed.s -o mixed
  $ ./mixed
