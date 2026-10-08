  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke.ll
  .text
  .globl\tcleanup (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcleanup,@function (esc)
  cleanup:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rbx, 8(%rsp) (esc)
  \tmovq\t%rax, %rbx (esc)
  \tcallq\tmay_throw@PLT (esc)
  \taddl\t%ebx, %eax (esc)
  \tmovq\t8(%rsp), %rbx (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .LBB0_3:
  \tmovl\t$1, %ebx (esc)
  \tmovq\t%rax, %r14 (esc)
  .LBB0_4:
  \tmovq\t(%rsp), %rdi (esc)
  \tcallq\tdestroy@PLT (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t%r14, %rdi (esc)
  \tcallq\t_Unwind_Resume@PLT (esc)
  \tud2 (esc)
  .LBB0_5:
  \tmovl\t$2, %ebx (esc)
  \tmovq\t%rax, %r14 (esc)
  \tjmp\t.LBB0_4 (esc)
  .Lfunc_end0:
  .size\tcleanup, .Lfunc_end0-cleanup (esc)
  .text
  .globl\tshared_normal (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshared_normal,@function (esc)
  shared_normal:
  \txorl\t%eax, %eax (esc)
  \ttestb\t%dil, %dil (esc)
  \tje\t.LBB1_3 (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \taddq\t$8, %rsp (esc)
  .LBB1_3:
  \tretq (esc)
  .LBB1_4:
  \tmovq\t%rax, %rdi (esc)
  \tcallq\t_Unwind_Resume@PLT (esc)
  \tud2 (esc)
  .Lfunc_end1:
  .size\tshared_normal, .Lfunc_end1-shared_normal (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
