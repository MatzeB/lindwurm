  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke.ll
  .text
  .globl\tcleanup (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcleanup,@function (esc)
  cleanup:
  \tpushq\t%rbx (esc)
  \tsubq\t$16, %rsp (esc)
  \tmovq\t%rdi, %rbx (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovq\t%rax, %rbx (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \taddl\t%ebx, %eax (esc)
  \taddq\t$16, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .LBB0_3:
  \tmovl\t$1, %ecx (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovq\t%rcx, %rbx (esc)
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
  \tmovl\t$2, %ecx (esc)
  \tmovq\t%rcx, %rbx (esc)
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
  \tjne\t.LBB1_2 (esc)
  .LBB1_1:
  \tretq (esc)
  .LBB1_2:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tjmp\t.LBB1_1 (esc)
  .LBB1_4:
  \tmovq\t%rax, %rdi (esc)
  \tcallq\t_Unwind_Resume@PLT (esc)
  \tud2 (esc)
  .Lfunc_end1:
  .size\tshared_normal, .Lfunc_end1-shared_normal (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
