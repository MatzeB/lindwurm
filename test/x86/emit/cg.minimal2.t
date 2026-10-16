Keep: whole-pipeline argument-return assembly and fixed result-register move.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/minimal2.ll
  .text
  .globl\tfoobar (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfoobar,@function (esc)
  foobar:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfoobar, .Lfunc_end0-foobar (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
