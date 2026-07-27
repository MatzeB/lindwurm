  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_globals.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_get_self (esc)
  .p2align\t4, 0x90 (esc)
  _get_self:
  LBB_entry:
  \tleaq\t_get_self(%rip), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_get_ptr (esc)
  .p2align\t4, 0x90 (esc)
  _get_ptr:
  LBB_entry:
  \tleaq\t_g_var(%rip), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_get_a (esc)
  .p2align\t4, 0x90 (esc)
  _get_a:
  LBB_entry:
  \tmovq\t_g_array(%rip,%rdi,2), %rax (esc)
  \tretq (esc)
  .data
  .globl\t_g_var (esc)
  _g_var:
  \t.long\t42 (esc)
