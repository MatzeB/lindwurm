  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/isel_store.ll
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\ts32 (esc)
  .p2align\t4, 0x90 (esc)
  s32:
  LBB_entry:
  \tmovl\t%esi, (%rdi) (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\ts64 (esc)
  .p2align\t4, 0x90 (esc)
  s64:
  LBB_entry:
  \tmovq\t%rsi, (%rdi) (esc)
  \tretq (esc)
  .section\t__TEXT,__text,regular,pure_instructions (esc)
  .build_version macos, 13, 0\tsdk_version 14, 2 (esc)
  .globl\tsi32 (esc)
  .p2align\t4, 0x90 (esc)
  si32:
  LBB_entry:
  \tmovl\t$42, (%rdi) (esc)
  \tretq (esc)
