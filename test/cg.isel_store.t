  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_store.ll
  .text
  .globl\ts32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\ts32,@function (esc)
  s32:
  \tmovl\t%esi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\ts32, .Lfunc_end0-s32 (esc)
  .text
  .globl\ts64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\ts64,@function (esc)
  s64:
  \tmovq\t%rsi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\ts64, .Lfunc_end1-s64 (esc)
  .text
  .globl\tsi32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi32,@function (esc)
  si32:
  \tmovl\t$42, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsi32, .Lfunc_end2-si32 (esc)
  .text
  .globl\tsi1_compare (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi1_compare,@function (esc)
  si1_compare:
  \tcmpl\t%edx, %esi (esc)
  \tsetl\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tmovb\t%al, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tsi1_compare, .Lfunc_end3-si1_compare (esc)
  .text
  .globl\tsi1_trunc (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi1_trunc,@function (esc)
  si1_trunc:
  \tandl\t$1, %esi (esc)
  \tmovb\t%sil, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tsi1_trunc, .Lfunc_end4-si1_trunc (esc)
  .text
  .globl\tsi1_true (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi1_true,@function (esc)
  si1_true:
  \tmovb\t$1, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tsi1_true, .Lfunc_end5-si1_true (esc)
  .text
  .globl\tsi12 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi12,@function (esc)
  si12:
  \tandl\t$4095, %esi (esc)
  \tmovw\t%si, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tsi12, .Lfunc_end6-si12 (esc)
  .text
  .globl\tsi12_minus_one (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi12_minus_one,@function (esc)
  si12_minus_one:
  \tmovw\t$4095, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tsi12_minus_one, .Lfunc_end7-si12_minus_one (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
