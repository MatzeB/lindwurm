  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/fcmp_branch.ll
  .text
  .globl\tbr_oeq (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_oeq,@function (esc)
  br_oeq:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjp\t1f (esc)
  \tje\t.LBB0_2 (esc)
  1:
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB0_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tbr_oeq, .Lfunc_end0-br_oeq (esc)
  .text
  .globl\tbr_ogt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ogt,@function (esc)
  br_ogt:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tja\t.LBB1_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB1_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tbr_ogt, .Lfunc_end1-br_ogt (esc)
  .text
  .globl\tbr_oge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_oge,@function (esc)
  br_oge:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjae\t.LBB2_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB2_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tbr_oge, .Lfunc_end2-br_oge (esc)
  .text
  .globl\tbr_olt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_olt,@function (esc)
  br_olt:
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tja\t.LBB3_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB3_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tbr_olt, .Lfunc_end3-br_olt (esc)
  .text
  .globl\tbr_ole (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ole,@function (esc)
  br_ole:
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tjae\t.LBB4_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB4_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tbr_ole, .Lfunc_end4-br_ole (esc)
  .text
  .globl\tbr_one (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_one,@function (esc)
  br_one:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjne\t.LBB5_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB5_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tbr_one, .Lfunc_end5-br_one (esc)
  .text
  .globl\tbr_ord (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ord,@function (esc)
  br_ord:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjnp\t.LBB6_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB6_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tbr_ord, .Lfunc_end6-br_ord (esc)
  .text
  .globl\tbr_ueq (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ueq,@function (esc)
  br_ueq:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tje\t.LBB7_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB7_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tbr_ueq, .Lfunc_end7-br_ueq (esc)
  .text
  .globl\tbr_ugt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ugt,@function (esc)
  br_ugt:
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tjb\t.LBB8_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB8_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tbr_ugt, .Lfunc_end8-br_ugt (esc)
  .text
  .globl\tbr_uge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_uge,@function (esc)
  br_uge:
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tjbe\t.LBB9_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB9_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tbr_uge, .Lfunc_end9-br_uge (esc)
  .text
  .globl\tbr_ult (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ult,@function (esc)
  br_ult:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjb\t.LBB10_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB10_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\tbr_ult, .Lfunc_end10-br_ult (esc)
  .text
  .globl\tbr_ule (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_ule,@function (esc)
  br_ule:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjbe\t.LBB11_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB11_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\tbr_ule, .Lfunc_end11-br_ule (esc)
  .text
  .globl\tbr_une (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_une,@function (esc)
  br_une:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjp\t.LBB12_2 (esc)
  \tjne\t.LBB12_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB12_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end12:
  .size\tbr_une, .Lfunc_end12-br_une (esc)
  .text
  .globl\tbr_uno (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbr_uno,@function (esc)
  br_uno:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tjp\t.LBB13_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB13_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  .size\tbr_uno, .Lfunc_end13-br_uno (esc)
  .text
  .globl\tselect_olt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tselect_olt,@function (esc)
  select_olt:
  \tucomiss\t%xmm0, %xmm1 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tcmovaq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end14:
  .size\tselect_olt, .Lfunc_end14-select_olt (esc)
  .text
  .globl\tselect_oeq (esc)
  .p2align\t4, 0x90 (esc)
  .type\tselect_oeq,@function (esc)
  select_oeq:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tcmoveq\t%rdi, %rax (esc)
  \tcmovpq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end15:
  .size\tselect_oeq, .Lfunc_end15-select_oeq (esc)
  .text
  .globl\tselect_une (esc)
  .p2align\t4, 0x90 (esc)
  .type\tselect_une,@function (esc)
  select_une:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tcmovneq\t%rdi, %rax (esc)
  \tcmovpq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end16:
  .size\tselect_une, .Lfunc_end16-select_une (esc)
  .text
  .globl\tvalue_oeq (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvalue_oeq,@function (esc)
  value_oeq:
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tsete\t%al (esc)
  \tsetnp\t%cl (esc)
  \tandl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  .size\tvalue_oeq, .Lfunc_end17-value_oeq (esc)
  .text
  .globl\tvalue_une (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvalue_une,@function (esc)
  value_une:
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tsetne\t%al (esc)
  \tsetp\t%cl (esc)
  \torl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end18:
  .size\tvalue_une, .Lfunc_end18-value_une (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
