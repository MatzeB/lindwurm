  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_address.ll
  .text
  .globl\t_l1 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l1,@function (esc)
  _l1:
  .LBB0_0:
  \tmovl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_l1, .Lfunc_end0-_l1 (esc)
  .text
  .globl\t_l2 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l2,@function (esc)
  _l2:
  .LBB1_0:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_l2, .Lfunc_end1-_l2 (esc)
  .text
  .globl\t_l3 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l3,@function (esc)
  _l3:
  .LBB2_0:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_l3, .Lfunc_end2-_l3 (esc)
  .text
  .globl\t_l4 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l4,@function (esc)
  _l4:
  .LBB3_0:
  \tmovl\t.Lg(%rip), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_l4, .Lfunc_end3-_l4 (esc)
  .text
  .globl\t_l10 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l10,@function (esc)
  _l10:
  .LBB4_0:
  \tmovl\t.Larr+28(%rip), %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_l10, .Lfunc_end4-_l10 (esc)
  .text
  .globl\t_l11 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l11,@function (esc)
  _l11:
  .LBB5_0:
  \tmovl\t.Larr(%rip,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_l11, .Lfunc_end5-_l11 (esc)
  .text
  .globl\t_l20 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l20,@function (esc)
  _l20:
  .LBB6_0:
  \tmovl\t12345, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\t_l20, .Lfunc_end6-_l20 (esc)
  .text
  .globl\t_l21 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l21,@function (esc)
  _l21:
  .LBB7_0:
  \tmovl\t12345(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\t_l21, .Lfunc_end7-_l21 (esc)
  .text
  .globl\t_l22 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l22,@function (esc)
  _l22:
  .LBB8_0:
  \tmovl\t12345(,%rdi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\t_l22, .Lfunc_end8-_l22 (esc)
  .text
  .globl\t_l23 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_l23,@function (esc)
  _l23:
  .LBB9_0:
  \tmovl\t12345(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\t_l23, .Lfunc_end9-_l23 (esc)
  .data
  .type\t.Lg,@object (esc)
  .Lg:
  \t.long\t42 (esc)
  .size\t.Lg, 4 (esc)
  .data
  .type\t.Larr,@object (esc)
  .Larr:
  \t.zero\t40 (esc)
  .size\t.Larr, 40 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
