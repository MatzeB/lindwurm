  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_zext.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_8 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_8:
  LBB_entry:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_16 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_16:
  LBB_entry:
  \tmovzwl\t%di, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_32:
  LBB_entry:
  \tmovl\t%edi, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_8_32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_8_32:
  LBB_entry:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_16_32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_16_32:
  LBB_entry:
  \tmovzwl\t%di, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_8_16 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_8_16:
  LBB_entry:
  \tmovzbl\t%dil, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_m8 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_m8:
  LBB_entry:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_m16 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_m16:
  LBB_entry:
  \tmovzwl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_m32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_m32:
  LBB_entry:
  \tmovl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_8m_32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_8m_32:
  LBB_entry:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_16m_32 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_16m_32:
  LBB_entry:
  \tmovzwl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_zext_8m_16 (esc)
  .p2align\t4, 0x90 (esc)
  _zext_8m_16:
  LBB_entry:
  \tmovzbl\t(%rdi), %eax (esc)
  \tretq (esc)
