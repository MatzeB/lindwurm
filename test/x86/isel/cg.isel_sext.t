  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_sext.ll
  .text
  .globl\t_sext_8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_8,@function (esc)
  _sext_8:
  \tmovsbq\t%dil, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\t_sext_8, .Lfunc_end0-_sext_8 (esc)
  .text
  .globl\t_sext_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_16,@function (esc)
  _sext_16:
  \tmovswq\t%di, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\t_sext_16, .Lfunc_end1-_sext_16 (esc)
  .text
  .globl\t_sext_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_32,@function (esc)
  _sext_32:
  \tmovslq\t%edi, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\t_sext_32, .Lfunc_end2-_sext_32 (esc)
  .text
  .globl\t_sext_8_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_8_32,@function (esc)
  _sext_8_32:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\t_sext_8_32, .Lfunc_end3-_sext_8_32 (esc)
  .text
  .globl\t_sext_16_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_16_32,@function (esc)
  _sext_16_32:
  \tmovswl\t%di, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\t_sext_16_32, .Lfunc_end4-_sext_16_32 (esc)
  .text
  .globl\t_sext_8_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_8_16,@function (esc)
  _sext_8_16:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\t_sext_8_16, .Lfunc_end5-_sext_8_16 (esc)
  .text
  .globl\t_sext_m8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_m8,@function (esc)
  _sext_m8:
  \tmovsbq\t(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\t_sext_m8, .Lfunc_end6-_sext_m8 (esc)
  .text
  .globl\t_sext_m16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_m16,@function (esc)
  _sext_m16:
  \tmovswq\t(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\t_sext_m16, .Lfunc_end7-_sext_m16 (esc)
  .text
  .globl\t_sext_m32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_m32,@function (esc)
  _sext_m32:
  \tmovslq\t(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\t_sext_m32, .Lfunc_end8-_sext_m32 (esc)
  .text
  .globl\t_sext_8m_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_8m_32,@function (esc)
  _sext_8m_32:
  \tmovsbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\t_sext_8m_32, .Lfunc_end9-_sext_8m_32 (esc)
  .text
  .globl\t_sext_16m_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_16m_32,@function (esc)
  _sext_16m_32:
  \tmovswl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\t_sext_16m_32, .Lfunc_end10-_sext_16m_32 (esc)
  .text
  .globl\t_sext_8m_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\t_sext_8m_16,@function (esc)
  _sext_8m_16:
  \tmovsbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\t_sext_8m_16, .Lfunc_end11-_sext_8m_16 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
