  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/load_null.ll
  .text
  .globl\tload_null (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_null,@function (esc)
  load_null:
  \t.cfi_startproc (esc)
  \tmovq\t0, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tload_null, .Lfunc_end0-load_null (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
