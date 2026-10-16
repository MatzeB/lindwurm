Loops whose body skips a rarely executed arm, as in nsieve-bits, ks and
sieve, are cut in front of their latch (doc/block_layout.md, "Rotation"):
the branch over the arm is the back edge, the arm jumps back, and each
iteration takes one branch whichever way it goes. The loop is entered by a
jump into its middle and leaves from its top. A loop around a call of the
function itself is entered once per call and keeps falling in and out.
loop_rotation.mi has the layout pass alone.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o rotation.s ${TESTDIR}/loop_rotation.ll
  $ show() { sed -n "/^$1:/,/^\.Lfunc_end/p" rotation.s; }
  $ show clear_bits
  clear_bits:
  \t.cfi_startproc (esc)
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
  \t.cfi_startproc (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \ttestq\t%rdi, %rdi (esc)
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
  \t.cfi_startproc (esc)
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
  $ show place
  place:
  \t.cfi_startproc (esc)
  \tcmpl\t%edx, %esi (esc)
  \tje\t.LBB3_6 (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%r14 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %r14, -24 (esc)
  \tpushq\t%r13 (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \t.cfi_offset %r13, -32 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 40 (esc)
  \t.cfi_offset %rbx, -40 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \tleal\t1(%rsi), %ebx (esc)
  \tmovq\t%rdi, %r15 (esc)
  \tmovq\t%rdx, %r14 (esc)
  \tmovq\t%rbx, %r13 (esc)
  \txorl\t%ebx, %ebx (esc)
  \t.p2align\t4 (esc)
  .LBB3_2:
  \tcmpb\t$0, (%r15,%rbx) (esc)
  \tje\t.LBB3_4 (esc)
  \tmovb\t$0, (%r15,%rbx) (esc)
  \tmovq\t%r15, %rdi (esc)
  \tmovq\t%r13, %rsi (esc)
  \tmovq\t%r14, %rdx (esc)
  \tcallq\tplace@PLT (esc)
  \tmovb\t$1, (%r15,%rbx) (esc)
  .LBB3_4:
  \tincl\t%ebx (esc)
  \tcmpl\t%ebx, %r14d (esc)
  \tjne\t.LBB3_2 (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 40 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tpopq\t%r13 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%r14 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB3_6:
  \t.cfi_restore %r15 (esc)
  \t.cfi_restore %r14 (esc)
  \t.cfi_restore %r13 (esc)
  \t.cfi_restore %rbx (esc)
  \tretq (esc)
  .Lfunc_end3:
