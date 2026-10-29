  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/call_operand_order.ll" -o call.s
  $ cg_test.py --check-regalloc "${TESTDIR}/call_operand_order_check.ll" -o check.s
  $ cc -w call.s check.s -o check
  $ ./check
