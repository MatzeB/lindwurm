  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc -o - ${TESTDIR}/narrow_read_modify_write.ll
  .text
  .globl\tdecrement_word_zero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdecrement_word_zero,@function (esc)
  decrement_word_zero:
  \txorl\t%eax, %eax (esc)
  \taddw\t$65535, (%rdi) (esc)
  \tsete\t%al (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tdecrement_word_zero, .Lfunc_end0-decrement_word_zero (esc)
  .text
  .globl\tsubtract_byte_negative (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsubtract_byte_negative,@function (esc)
  subtract_byte_negative:
  \txorl\t%eax, %eax (esc)
  \tsubb\t%sil, (%rdi) (esc)
  \tsets\t%al (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tsubtract_byte_negative, .Lfunc_end1-subtract_byte_negative (esc)
  .text
  .globl\tmask_word_nonzero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmask_word_nonzero,@function (esc)
  mask_word_nonzero:
  \txorl\t%eax, %eax (esc)
  \tandw\t$32768, (%rdi) (esc)
  \tseta\t%al (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tmask_word_nonzero, .Lfunc_end2-mask_word_nonzero (esc)
  .text
  .globl\txor_byte_sign (esc)
  .p2align\t4, 0x90 (esc)
  .type\txor_byte_sign,@function (esc)
  xor_byte_sign:
  \txorl\t%eax, %eax (esc)
  \txorb\t%sil, (%rdi) (esc)
  \tsetns\t%al (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\txor_byte_sign, .Lfunc_end3-xor_byte_sign (esc)
  .text
  .globl\tdecrement_word_call (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdecrement_word_call,@function (esc)
  decrement_word_call:
  \tpushq\t%rbx (esc)
  \tmovzwl\t(%rdi), %ebx (esc)
  \tmovq\t%rbx, %rax (esc)
  \taddw\t$65535, %ax (esc)
  \tmovw\t%ax, (%rdi) (esc)
  \tcallq\tchange16@PLT (esc)
  \taddw\t$65535, %bx (esc)
  \tje\t.LBB4_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .LBB4_2:
  \tmovl\t$1, %eax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tdecrement_word_call, .Lfunc_end4-decrement_word_call (esc)
  .text
  .globl\tincrement_byte_positive (esc)
  .p2align\t4, 0x90 (esc)
  .type\tincrement_byte_positive,@function (esc)
  increment_byte_positive:
  \tmovzbl\t(%rdi), %eax (esc)
  \tincl\t%eax (esc)
  \tmovb\t%al, (%rdi) (esc)
  \ttestb\t%al, %al (esc)
  \tsetg\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tincrement_byte_positive, .Lfunc_end5-increment_byte_positive (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
