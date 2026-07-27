  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_address.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l1 (esc)
  .p2align\t4, 0x90 (esc)
  _l1:
  LBB_entry:
  \tmovl\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l2 (esc)
  .p2align\t4, 0x90 (esc)
  _l2:
  LBB_entry:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l3 (esc)
  .p2align\t4, 0x90 (esc)
  _l3:
  LBB_entry:
  \tmovl\t(%rdi,%rsi,8), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l4 (esc)
  .p2align\t4, 0x90 (esc)
  _l4:
  LBB_entry:
  \tmovl\tg(%rip), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l10 (esc)
  .p2align\t4, 0x90 (esc)
  _l10:
  LBB_entry:
  \tmovl\tarr+28(%rip), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l11 (esc)
  .p2align\t4, 0x90 (esc)
  _l11:
  LBB_entry:
  \tmovl\tarr(%rip,%rdi,4), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l20 (esc)
  .p2align\t4, 0x90 (esc)
  _l20:
  LBB_entry:
  \tmovl\t12345, %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l21 (esc)
  .p2align\t4, 0x90 (esc)
  _l21:
  LBB_entry:
  \tmovl\t12345(%rdi), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l22 (esc)
  .p2align\t4, 0x90 (esc)
  _l22:
  LBB_entry:
  \tmovl\t12345(,%rdi,4), %eax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_l23 (esc)
  .p2align\t4, 0x90 (esc)
  _l23:
  LBB_entry:
  \tmovl\t12345(%rdi,%rsi,4), %eax (esc)
  \tretq (esc)
  .data
  g:
  \t.long\t42 (esc)
  .data
  arr:
  \t.zero\t40 (esc)
