Run callbr (asm goto): label operands, outputs on every edge, indirect
targets with other predecessors, several labels and a loop's back edge.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/asm_goto.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/asm_goto_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
