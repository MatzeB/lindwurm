  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_poison_argument.ll
  .text
  .globl\tpoison_argument (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpoison_argument,@function (esc)
  poison_argument:
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%rbx (esc)
  \tmovq\t%rdi, %rbx (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \txorl\t%edi, %edi (esc)
  \txorl\t%esi, %esi (esc)
  \tcallq\t*%rbx (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_2:
  \tpopq\t%rbx (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpoison_argument, .Lfunc_end0-poison_argument (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
