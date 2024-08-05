  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_gep.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_gep_7 (esc)
  .p2align\t4, 0x90 (esc)
  _gep_7:
  LBB_entry:
  \tleaq\t28(%rdi), %rax (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_gep_a (esc)
  .p2align\t4, 0x90 (esc)
  _gep_a:
  LBB_entry:
  \tleaq\t(%rdi,%rsi,4), %rax (esc)
  \tretq (esc)
