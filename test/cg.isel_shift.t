  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_shift.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_shl_7 (esc)
  .p2align\t4, 0x90 (esc)
  _shl_7:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tshll\t$7, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_shl (esc)
  .p2align\t4, 0x90 (esc)
  _shl:
  LBB_entry:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshll\t%cl, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_ashr_7 (esc)
  .p2align\t4, 0x90 (esc)
  _ashr_7:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$7, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_ashr (esc)
  .p2align\t4, 0x90 (esc)
  _ashr:
  LBB_entry:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t%cl, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_lshr_7 (esc)
  .p2align\t4, 0x90 (esc)
  _lshr_7:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t$7, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_lshr (esc)
  .p2align\t4, 0x90 (esc)
  _lshr:
  LBB_entry:
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
