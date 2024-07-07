  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/simple_sub.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\tadd_two (esc)
  .p2align\t4, 0x90 (esc)
  add_two:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)
