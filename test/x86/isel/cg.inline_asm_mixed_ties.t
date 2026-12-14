A tied input can read the whole register even when the output is narrower.
The input of a wider named or class output is extended before the asm.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_mixed_ties.ll" -o mixed.s
  $ cc -w mixed.s -o mixed
  $ ./mixed

The wider transfer and narrower default spelling survive MIR readback.
The verifier rejects a template entry that names the state as a register.

  $ cg_test.py --capture --capture-to-end --stop-after=x86.isel.x86_select_instructions "${TESTDIR}/inline_asm_mixed_ties.ll" -o mixed.mi
  $ cg_test.py --start-before=x86.combine.x86_combine --asm=full --check-regalloc mixed.mi -o roundtrip.s
  $ cmp mixed.s roundtrip.s
  $ sed 's/"r1:32"/"r0:32"/g' mixed.mi > broken.mi
  $ cg_test.py --start-before=x86.combine.x86_combine broken.mi > broken.out 2>&1
  [1]
  $ grep -m1 -o 'inline asm operand 0 has no register binding' broken.out
  inline asm operand 0 has no register binding
