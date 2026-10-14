Loops whose body skips a rarely executed arm, as in nsieve-bits, ks and
sieve, are cut in front of their latch (doc/block_layout.md, "Rotation"):
the branch over the arm is the back edge, the arm jumps back, and each
iteration takes one branch whichever way it goes. The loop is entered by a
jump into its middle and leaves from its top. loop_rotation.mi has the
layout pass alone.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o rotation.s ${TESTDIR}/loop_rotation.ll
  $ show() { sed -n "/^$1:/,/^\.Lfunc_end/p" rotation.s; }
  $ show clear_bits
  clear_bits:
  \tmovq\t%rsi, %rcx (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \taddl\t%esi, %ecx (esc)
  \tcmpl\t%edx, %ecx (esc)
  \tja\t.LBB0_4 (esc)
  .LBB0_2:
  \tmovq\t%rcx, %rax (esc)
  \tshrl\t$5, %eax (esc)
  \tmovl\t(%rdi,%rax,4), %r8d (esc)
  \tbtl\t%ecx, %r8d (esc)
  \tjae\t.LBB0_1 (esc)
  \tmovl\t$1, %r9d (esc)
  \tshll\t%cl, %r9d (esc)
  \txorl\t%r9d, %r8d (esc)
  \tmovl\t%r8d, (%rdi,%rax,4) (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_4:
  \tretq (esc)
  .Lfunc_end0:
  $ show sum_matching
  sum_matching:
  \ttestq\t%rdi, %rdi (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tjne\t.LBB1_3 (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB1_2:
  \tmovq\t(%rdi), %rdi (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB1_5 (esc)
  .LBB1_3:
  \tcmpq\t%rsi, 8(%rdi) (esc)
  \tjne\t.LBB1_2 (esc)
  \taddss\t16(%rdi), %xmm0 (esc)
  \tjmp\t.LBB1_2 (esc)
  .LBB1_5:
  \tretq (esc)
  .Lfunc_end1:
  $ show sieve
  sieve:
  \tmovl\t$2, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB2_4 (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tmovb\t$0, (%rdi,%rdx) (esc)
  \taddq\t%rax, %rdx (esc)
  \tcmpq\t%rsi, %rdx (esc)
  \tjb\t.LBB2_1 (esc)
  .LBB2_2:
  \tincl\t%ecx (esc)
  .LBB2_3:
  \tincq\t%rax (esc)
  \tcmpq\t%rsi, %rax (esc)
  \tje\t.LBB2_6 (esc)
  .LBB2_4:
  \tcmpb\t$0, (%rdi,%rax) (esc)
  \tje\t.LBB2_3 (esc)
  \tleaq\t(%rax,%rax), %rdx (esc)
  \tcmpq\t%rsi, %rdx (esc)
  \tjb\t.LBB2_1 (esc)
  \tjmp\t.LBB2_2 (esc)
  .LBB2_6:
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
