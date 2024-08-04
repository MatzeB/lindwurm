  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_sext.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_8 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_8:
  LBB_entry:
  \tmovsbq\t%dil, %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_16 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_16:
  LBB_entry:
  \tmovswq\t%di, %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_32:
  LBB_entry:
  \tmovslq\t%edi, %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_8_32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_8_32:
  LBB_entry:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_16_32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_16_32:
  LBB_entry:
  \tmovswl\t%di, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_8_16 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_8_16:
  LBB_entry:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_m8 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_m8:
  LBB_entry:
  \tmovsbq\t(%rdi), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_m16 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_m16:
  LBB_entry:
  \tmovswq\t(%rdi), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_m32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_m32:
  LBB_entry:
  \tmovslq\t(%rdi), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_8m_32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_8m_32:
  LBB_entry:
  \tmovsbl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_16m_32 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_16m_32:
  LBB_entry:
  \tmovswl\t(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_sext_8m_16 (esc)
  .p2align\t4, 0x90 (esc)
  _sext_8m_16:
  LBB_entry:
  \tmovsbl\t(%rdi), %eax (esc)
  \tretq (esc)
