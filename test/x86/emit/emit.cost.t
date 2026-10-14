Keep: post-layout cost reports, fallthrough/epilogue integration and CLI output.

Post-layout costs include the lowered prologue and epilogue instructions. A
frameless leaf is unchanged; an ordinary call needs a prologue and epilogue.
Two return paths add two static epilogues, but only one executes per entry.
Tail jumps restore the frame too. Before layout, all unconditional jumps count;
after layout, only actual fallthroughs are discounted.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --regalloc-cost --emit-cost -o costs.s ${TESTDIR}/emit_cost.ll > stdout
  Register allocation cost for leaf (heuristic units):
    static: 2.000 -> 2.000 (+0.000)
    weighted per entry: 2.000 -> 2.000 (+0.000)
  Function cost after block layout for leaf (heuristic units):
    static: 2.000
    weighted per entry: 2.000
  Register allocation cost for framed (heuristic units):
    static: 5.000 -> 5.000 (+0.000)
    weighted per entry: 5.000 -> 5.000 (+0.000)
  Function cost after block layout for framed (heuristic units):
    static: 9.000
    weighted per entry: 9.000
  Register allocation cost for split_return (heuristic units):
    static: 9.000 -> 9.000 (+0.000)
    weighted per entry: 7.000 -> 7.000 (+0.000)
  Function cost after block layout for split_return (heuristic units):
    static: 15.000
    weighted per entry: 11.000
  Register allocation cost for framed_tail (heuristic units):
    static: 4.000 -> 4.000 (+0.000)
    weighted per entry: 4.000 -> 4.000 (+0.000)
  Function cost after block layout for framed_tail (heuristic units):
    static: 8.000
    weighted per entry: 8.000

Reporting goes to stderr and leaves assembly identical. Stopping before
block layout produces no post-layout cost report.

  $ test ! -s stdout
  $ cg_test.py -o plain.s ${TESTDIR}/emit_cost.ll
  $ cmp plain.s costs.s
  $ cg_test.py --emit-cost -o only.s ${TESTDIR}/emit_cost.ll > stdout 2> report
  $ test ! -s stdout
  $ cmp plain.s only.s
  $ grep -c '^Function cost after block layout' report
  4
  $ cg_test.py --emit-cost --stop-after=x86.frame.x86_layout_frame -o stopped.mi ${TESTDIR}/emit_cost.ll
