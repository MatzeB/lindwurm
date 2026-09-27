  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_lea_flags.ll
  .text
  .globl\tlea_flags (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlea_flags,@function (esc)
  lea_flags:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tmovq\t%rdi, 8(%rsp) (esc)
  \tmovq\t%rbx, 16(%rsp) (esc)
  \txorl\t%ebx, %ebx (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t(%rsp), %rsi (esc)
  \tmovq\t8(%rsp), %rdi (esc)
  .LBB0_2:
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\t*%rsi (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \tincq\t%rax (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t%rax, (%rcx) (esc)
  \ttestb\t%bl, %bl (esc)
  \tje\t.LBB0_1 (esc)
  \ttestq\t%rax, %rax (esc)
  \tje\t.LBB0_8 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t(%rax), %rcx (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\t*%rax (esc)
  \tmovq\t%rbx, %rax (esc)
  \tmovq\t16(%rsp), %rbx (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .LBB0_6:
  \tmovq\t%rbx, %rax (esc)
  \tmovq\t16(%rsp), %rbx (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .LBB0_8:
  \tmovq\t(%rsp), %rax (esc)
  \tmovl\t$0, (%rax) (esc)
  \tmovq\t(%rax), %rax (esc)
  \tmovq\t%rbx, %rax (esc)
  \tmovq\t16(%rsp), %rbx (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tlea_flags, .Lfunc_end0-lea_flags (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
