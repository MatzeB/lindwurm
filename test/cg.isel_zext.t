  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_zext.ll
  .text
  .globl\t_zext_8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_8,@function (esc)
  _zext_8:
  .LBB0_0:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_zext_8, .Lfunc_end0-_zext_8 (esc)
  .text
  .globl\t_zext_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_16,@function (esc)
  _zext_16:
  .LBB1_0:
  \tmovzwl\t%di, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_zext_16, .Lfunc_end1-_zext_16 (esc)
  .text
  .globl\t_zext_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_32,@function (esc)
  _zext_32:
  .LBB2_0:
  \tmovl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_zext_32, .Lfunc_end2-_zext_32 (esc)
  .text
  .globl\t_zext_8_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_8_32,@function (esc)
  _zext_8_32:
  .LBB3_0:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_zext_8_32, .Lfunc_end3-_zext_8_32 (esc)
  .text
  .globl\t_zext_16_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_16_32,@function (esc)
  _zext_16_32:
  .LBB4_0:
  \tmovzwl\t%di, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_zext_16_32, .Lfunc_end4-_zext_16_32 (esc)
  .text
  .globl\t_zext_8_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_8_16,@function (esc)
  _zext_8_16:
  .LBB5_0:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_zext_8_16, .Lfunc_end5-_zext_8_16 (esc)
  .text
  .globl\t_zext_m8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_m8,@function (esc)
  _zext_m8:
  .LBB6_0:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\t_zext_m8, .Lfunc_end6-_zext_m8 (esc)
  .text
  .globl\t_zext_m16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_m16,@function (esc)
  _zext_m16:
  .LBB7_0:
  \tmovzwl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\t_zext_m16, .Lfunc_end7-_zext_m16 (esc)
  .text
  .globl\t_zext_m32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_m32,@function (esc)
  _zext_m32:
  .LBB8_0:
  \tmovl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\t_zext_m32, .Lfunc_end8-_zext_m32 (esc)
  .text
  .globl\t_zext_8m_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_8m_32,@function (esc)
  _zext_8m_32:
  .LBB9_0:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\t_zext_8m_32, .Lfunc_end9-_zext_8m_32 (esc)
  .text
  .globl\t_zext_16m_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_16m_32,@function (esc)
  _zext_16m_32:
  .LBB10_0:
  \tmovzwl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\t_zext_16m_32, .Lfunc_end10-_zext_16m_32 (esc)
  .text
  .globl\t_zext_8m_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_zext_8m_16,@function (esc)
  _zext_8m_16:
  .LBB11_0:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\t_zext_8m_16, .Lfunc_end11-_zext_8m_16 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
