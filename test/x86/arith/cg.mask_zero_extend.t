  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py -o - ${TESTDIR}/mask_zero_extend.ll
  .text
  .globl\tmask_word_shift (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmask_word_shift,@function (esc)
  mask_word_shift:
  \t.cfi_startproc (esc)
  \tmovzwl\t%di, %eax (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tmask_word_shift, .Lfunc_end0-mask_word_shift (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tmask_byte_keep_source (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmask_byte_keep_source,@function (esc)
  mask_byte_keep_source:
  \t.cfi_startproc (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tshlq\t$16, %rax (esc)
  \txorq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tmask_byte_keep_source, .Lfunc_end1-mask_byte_keep_source (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
