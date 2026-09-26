  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_poison_argument.ll
  .text
  .globl\tpoison_argument (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpoison_argument,@function (esc)
  poison_argument:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \txorl\t%eax, %eax (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t(%rsp), %rdi (esc)
  \txorl\t%eax, %eax (esc)
  .LBB0_2:
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rax, %rsi (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tcallq\t*%rcx (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_3:
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpoison_argument, .Lfunc_end0-poison_argument (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
