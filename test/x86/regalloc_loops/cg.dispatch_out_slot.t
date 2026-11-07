An interpreter loop carrying more values than there are callee-saved
registers: the join at the latch keeps the stack copies its edges bring
(dispatch_out_slot.mi), and the program still computes what llc's code does.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/dispatch_out_slot.ll -o slot.s
  $ cg_test.py ${TESTDIR}/dispatch_out_slot_check.ll -o check.s
  $ cc -w slot.s check.s -o check
  $ ./check
