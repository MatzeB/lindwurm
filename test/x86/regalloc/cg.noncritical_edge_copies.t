  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc --start-before=x86.regalloc.x86_allocate_registers --asm=full "${TESTDIR}/noncritical_edge_copies.mi" -o edges.s
  $ cg_test.py --check-regalloc "${TESTDIR}/noncritical_edge_copies_check.ll" -o check.s
  $ cc -w edges.s check.s -o check
  $ ./check

Unsplit, the copy for one successor would overwrite the other's value:

  $ cg_test.py --start-before=x86.regalloc.x86_allocate_registers "${TESTDIR}/noncritical_edge_copies_unsplit.mi" -o unsplit.s 2>&1 | tail -1
  AssertionError: entry: $RSI is reserved at the terminator (read by it or by another successor); the edge needs a block of its own, split before allocation (doc/regalloc.md, "Edge reconciliation")
