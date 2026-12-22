The constraints Q and R take the registers llc gives them: Q RAX, RBX, RCX
or RDX, which have a high byte; R the eight legacy registers. Each function
leaves one register of its class; the templates show which, and the checker
runs them.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc ${TESTDIR}/inline_asm_qr.ll -o qr.s
  $ grep -A1 '#APP' qr.s | grep -v '#APP\|^--'
  \tmovb %dh, %dl (esc)
  \tmovb %cl, %dh (esc)
  \tleaq 1(%rbp), %rbp (esc)
  \taddw %cx, %dx (esc)
  \tmovzbl %dl, %edx (esc)
  \tmovzwl %dx, %edx (esc)
  \tmovl %edx, %edx (esc)
  \tmovzbl %dl, %edx (esc)
  \tmovzbl %sil, %esi (esc)
  \tmovzwl %si, %esi (esc)
  \tmovl %esi, %esi (esc)
  \tmovzbl %sil, %esi (esc)
  $ cg_test.py ${TESTDIR}/inline_asm_qr_check.ll -o check.s
  $ cc -w qr.s check.s -o check
  $ ./check

${0:h} of an operand without a high byte is refused input, named by
function and template in llc's words, from the driver and from the external
backend alike; llc refuses it too.

  $ cg_test.py ${TESTDIR}/inline_asm_qr_reject.ll -o out.s
  error: @no_high_byte: invalid operand in inline asm: '# ${0:h}'
  [1]
  $ llpc_backend.py ${TESTDIR}/inline_asm_qr_reject.ll -o out.s
  llpc_backend.py: @no_high_byte: invalid operand in inline asm: '# ${0:h}'
  [1]
  $ llc ${TESTDIR}/inline_asm_qr_reject.ll -o /dev/null 2>&1 | grep -o 'invalid operand in inline asm'
  invalid operand in inline asm
