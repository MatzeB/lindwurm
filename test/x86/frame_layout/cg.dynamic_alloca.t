  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/dynamic_alloca.ll
  .text
  .globl\tvla (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvla,@function (esc)
  vla:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rbp, (%rsp) (esc)
  \tleaq\t(%rsp), %rbp (esc)
  \tmovl\t%edi, %edi (esc)
  \tleaq\t15(,%rdi,8), %rdi (esc)
  \tandq\t$-16, %rdi (esc)
  \tsubq\t%rdi, %rsp (esc)
  \tmovq\t%rsp, %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \tleaq\t(%rbp), %rsp (esc)
  \tmovq\t(%rbp), %rbp (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tvla, .Lfunc_end0-vla (esc)
  .text
  .globl\tbranches (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbranches,@function (esc)
  branches:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rbp, (%rsp) (esc)
  \tleaq\t(%rsp), %rbp (esc)
  \ttestb\t$1, %dil (esc)
  \tje\t.LBB1_2 (esc)
  \tsubq\t$16000, %rsp (esc)
  \tmovq\t%rsp, %rdi (esc)
  \tjmp\t.LBB1_3 (esc)
  .LBB1_2:
  \tleaq\t15(,%rsi,8), %rsi (esc)
  \tandq\t$-16, %rsi (esc)
  \tsubq\t%rsi, %rsp (esc)
  \tmovq\t%rsp, %rdi (esc)
  .LBB1_3:
  \tcallq\tuse@PLT (esc)
  \tleaq\t(%rbp), %rsp (esc)
  \tmovq\t(%rbp), %rbp (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tbranches, .Lfunc_end1-branches (esc)
  .text
  .globl\ttwo (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttwo,@function (esc)
  two:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rbp, (%rsp) (esc)
  \tleaq\t(%rsp), %rbp (esc)
  \tleaq\t15(,%rdi,4), %rdi (esc)
  \tandq\t$-16, %rdi (esc)
  \tsubq\t%rdi, %rsp (esc)
  \tmovq\t%rsp, %rax (esc)
  \tsubq\t%rdi, %rsp (esc)
  \tmovq\t%rsp, %rsi (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcallq\tuse2@PLT (esc)
  \tleaq\t(%rbp), %rsp (esc)
  \tmovq\t(%rbp), %rbp (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\ttwo, .Lfunc_end2-two (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
