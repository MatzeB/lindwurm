  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_store.ll
  .text
  .globl\ts32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\ts32,@function (esc)
  s32:
  .LBB0_0:
  \tmovl\t%esi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\ts32, .Lfunc_end0-s32 (esc)
  .text
  .globl\ts64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\ts64,@function (esc)
  s64:
  .LBB1_0:
  \tmovq\t%rsi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\ts64, .Lfunc_end1-s64 (esc)
  .text
  .globl\tsi32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsi32,@function (esc)
  si32:
  .LBB2_0:
  \tmovl\t$42, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsi32, .Lfunc_end2-si32 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
