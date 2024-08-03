  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/abs.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\t_my_abs (esc)
  .p2align\t4, 0x90 (esc)
  _my_abs:
  LBB_entry:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  \tretq (esc)
