  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc --start-before=x86.regalloc.x86_allocate_registers --asm=full "${TESTDIR}/noncritical_edge_copies.mi" -o edges.s
  $ cg_test.py --check-regalloc "${TESTDIR}/noncritical_edge_copies_check.ll" -o check.s
  $ cc -w edges.s check.s -o check
  $ ./check
