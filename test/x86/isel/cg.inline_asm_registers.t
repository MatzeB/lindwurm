Inline assembly that leaves too few registers is refused input, named by
function and template in llc's words, from the driver and from the
external backend alike; llc refuses it too.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py ${TESTDIR}/inline_asm_registers_reject.ll -o out.s
  error: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ llpc_backend.py ${TESTDIR}/inline_asm_registers_reject.ll -o out.s
  llpc_backend.py: @too_many: inline assembly requires more registers than available: 'mov $$1, $0'
  [1]
  $ llc ${TESTDIR}/inline_asm_registers_reject.ll -o /dev/null 2>&1 | grep -o 'inline assembly requires more registers than available'
  inline assembly requires more registers than available
