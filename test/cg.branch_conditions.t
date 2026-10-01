  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/branch_conditions.ll
  .text
  .globl\tkeep (esc)
  .p2align\t4, 0x90 (esc)
  .type\tkeep,@function (esc)
  keep:
  \tcmpl\t%esi, %edi (esc)
  \tsetne\t%al (esc)
  \ttestl\t%edi, %edi (esc)
  \tmovzbl\t%al, %eax (esc)
  \tsetne\t%cl (esc)
  \tmovzbl\t%cl, %ecx (esc)
  \tandl\t%eax, %ecx (esc)
  \ttestb\t%cl, %cl (esc)
  \tjne\t.LBB0_2 (esc)
  \tretq (esc)
  .LBB0_2:
  \tjmp\tf@PLT (esc)
  .Lfunc_end0:
  .size\tkeep, .Lfunc_end0-keep (esc)
  .text
  .globl\tloop (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop,@function (esc)
  loop:
  \tdecq\t%rdi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tjmp\t.LBB1_2 (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tcmpl\t%esi, %eax (esc)
  \tmovq\t%rcx, %rax (esc)
  \tje\t.LBB1_3 (esc)
  .LBB1_2:
  \tleaq\t1(%rax), %rcx (esc)
  \tmovzbl\t1(%rax), %eax (esc)
  \ttestl\t%eax, %eax (esc)
  \tjne\t.LBB1_1 (esc)
  .LBB1_3:
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tloop, .Lfunc_end1-loop (esc)
  .text
  .globl\tchain (esc)
  .p2align\t4, 0x90 (esc)
  .type\tchain,@function (esc)
  chain:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$4294965248, %eax (esc)
  \tcmpl\t$55296, %eax (esc)
  \tmovl\t$65533, %eax (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tcmovel\t%eax, %ecx (esc)
  \tcmpl\t$128, %edi (esc)
  \tcmovgel\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tchain, .Lfunc_end2-chain (esc)
  .text
  .globl\tphi_part (esc)
  .p2align\t4, 0x90 (esc)
  .type\tphi_part,@function (esc)
  phi_part:
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tjmp\t.LBB3_2 (esc)
  \t.p2align\t4 (esc)
  .LBB3_1:
  \tmovq\t%rdx, %rcx (esc)
  .LBB3_2:
  \tmovslq\t%eax, %rdx (esc)
  \tmovl\t(%rdi,%rdx,4), %edx (esc)
  \tcmpl\t$7, %edx (esc)
  \tleal\t1(%rax), %eax (esc)
  \tsete\t%dl (esc)
  \tmovzbl\t%dl, %edx (esc)
  \tcmpl\t%esi, %eax (esc)
  \tjl\t.LBB3_1 (esc)
  \ttestb\t%cl, %cl (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tjne\t.LBB3_2 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tphi_part, .Lfunc_end3-phi_part (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
