  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/abs.ll
  .text
  .globl\t_my_abs (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_my_abs,@function (esc)
  _my_abs:
  .LBB0_0:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_my_abs, .Lfunc_end0-_my_abs (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
