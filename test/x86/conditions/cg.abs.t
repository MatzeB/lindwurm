Keep: final NEG/TEST/CMOV assembly; pass selection is covered in isel/.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/../../inputs/abs.ll
  .text
  .globl\t_my_abs (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_my_abs,@function (esc)
  _my_abs:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \ttestl\t%edi, %edi (esc)
  \tcmovnsl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_my_abs, .Lfunc_end0-_my_abs (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
