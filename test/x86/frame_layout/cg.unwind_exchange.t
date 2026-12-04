Step through a full-register exchange with the unwinder and recover both
callee-saved register values at the caller.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --run-pass=x86.emit.x86_emit_function --asm=full "${TESTDIR}/unwind_exchange_asm.mi" -o exchange.s
  $ cg_test.py "${TESTDIR}/unwind_exchange_check.ll" -o check.s
  $ cc -w exchange.s check.s -o check
  $ ./check
