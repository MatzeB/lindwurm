The return register and memory address matter as much as the opcode:
register, immediate and folded-load forms must compute the same low 32/64
bits, including negative immediates and operands with their high bit set.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o bitwise.s ${TESTDIR}/isel_bitwise.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' bitwise.s
  _and32_reg:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  _and32_imm:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$305419896, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  _and32_load:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  _and64_reg:
  \tmovq\t%rdi, %rax (esc)
  \tandq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  _and64_imm:
  \tmovq\t%rdi, %rax (esc)
  \tandq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end4:
  _and64_load:
  \tmovq\t%rdi, %rax (esc)
  \tandq\t(%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  _or32_reg:
  \tmovq\t%rdi, %rax (esc)
  \torl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  _or32_imm:
  \tmovq\t%rdi, %rax (esc)
  \torl\t$305419896, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  _or32_load:
  \tmovq\t%rdi, %rax (esc)
  \torl\t(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  _or64_reg:
  \tmovq\t%rdi, %rax (esc)
  \torq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  _or64_imm:
  \tmovq\t%rdi, %rax (esc)
  \torq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  _or64_load:
  \tmovq\t%rdi, %rax (esc)
  \torq\t(%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end11:
  _xor32_reg:
  \tmovq\t%rdi, %rax (esc)
  \txorl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  _xor32_imm:
  \tmovq\t%rdi, %rax (esc)
  \txorl\t$305419896, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  _xor32_load:
  \tmovq\t%rdi, %rax (esc)
  \txorl\t(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  _xor64_reg:
  \tmovq\t%rdi, %rax (esc)
  \txorq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end15:
  _xor64_imm:
  \tmovq\t%rdi, %rax (esc)
  \tnotq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end16:
  _xor64_load:
  \tmovq\t%rdi, %rax (esc)
  \txorq\t(%rsi), %rax (esc)
  \tretq (esc)
  .Lfunc_end17:
