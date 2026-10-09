  $ PATH=${TESTDIR}/..:$PATH

The next node loads into a register of its own, and the back edge shifts
the current node into the previous node's register with two moves:

  $ cg_test.py ${TESTDIR}/regalloc_list_walk.ll
  .text
  .globl\tlist_walk (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlist_walk,@function (esc)
  list_walk:
  \tmovq\t%rsi, %rax (esc)
  \tjmp\t.LBB0_3 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t8(%rdi), %rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tje\t.LBB0_5 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tmovq\t%rcx, %rdi (esc)
  .LBB0_3:
  \tcmpl\t%edx, (%rax) (esc)
  \tjne\t.LBB0_1 (esc)
  .LBB0_4:
  \tretq (esc)
  .LBB0_5:
  \tmovq\t%rdi, %rax (esc)
  \tjmp\t.LBB0_4 (esc)
  .Lfunc_end0:
  .size\tlist_walk, .Lfunc_end0-list_walk (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
