  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/minimal2.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\tfoobar (esc)
  .p2align\t4, 0x90 (esc)
  foobar:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
