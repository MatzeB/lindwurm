  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/discarded_intrinsics.ll
  .text
  .globl\tfacts (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfacts,@function (esc)
  facts:
  \tmovl\t(%rdi), %edi (esc)
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfacts, .Lfunc_end0-facts (esc)
  .section\t.rodata (esc)
  .type\t.L.str,@object (esc)
  .L.str:
  \t.asciz\t"note" (esc)
  .size\t.L.str, 5 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
