The list comparison and old-byte test stay adjacent to their conditional
branches through allocation, edge moves and late combining. The list advances
in place after the select diamond; the byte load precedes TEST.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/macro_fusion.ll | sed -n '/^list_sum:/,/^\.Lfunc_end/p; /^byte_flags:/,/^\.Lfunc_end/p'
  list_sum:
  \t.cfi_startproc (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tjne\t.LBB0_3 (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tmovq\t(%rdi), %rdi (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB0_5 (esc)
  .LBB0_3:
  \tcmpq\t%rsi, 8(%rdi) (esc)
  \tjne\t.LBB0_2 (esc)
  \taddss\t%xmm1, %xmm0 (esc)
  \tjmp\t.LBB0_2 (esc)
  .LBB0_5:
  \tretq (esc)
  .Lfunc_end0:
  byte_flags:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB1_2 (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tincq\t%rcx (esc)
  \tmovq\t%r8, %rdx (esc)
  \tcmpq\t%rcx, %rsi (esc)
  \tje\t.LBB1_4 (esc)
  .LBB1_2:
  \tmovzbl\t(%rdi,%rcx), %r8d (esc)
  \ttestl\t$1, %edx (esc)
  \tje\t.LBB1_1 (esc)
  \taddl\t%r8d, %eax (esc)
  \tjmp\t.LBB1_1 (esc)
  .LBB1_4:
  \tretq (esc)
  .Lfunc_end1:
