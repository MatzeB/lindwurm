  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_poison_argument.ll
  .text
  .globl\tpoison_argument (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpoison_argument,@function (esc)
  poison_argument:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%r15, (%rsp) (esc)
  \tmovq\t%rbx, 8(%rsp) (esc)
  \txorl\t%ebx, %ebx (esc)
  \tmovq\t%rdi, %r15 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rbx, %rdi (esc)
  \tmovq\t%rbx, %rsi (esc)
  \tcallq\t*%r15 (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_2:
  \tmovq\t8(%rsp), %rbx (esc)
  \tmovq\t(%rsp), %r15 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpoison_argument, .Lfunc_end0-poison_argument (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
