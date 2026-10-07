  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/switch_lowering.ll
  .text
  .globl\tmasks (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmasks,@function (esc)
  masks:
  \tcmpl\t$7, %edi (esc)
  \tjbe\t.LBB0_2 (esc)
  \tretq (esc)
  .LBB0_2:
  \tmovl\t$244, %eax (esc)
  \tbtl\t%edi, %eax (esc)
  \tjb\t.LBB0_5 (esc)
  \tmovl\t$3, %eax (esc)
  \tbtl\t%edi, %eax (esc)
  \tjb\t.LBB0_6 (esc)
  \tjmp\ta@PLT (esc)
  .LBB0_5:
  \tjmp\tc@PLT (esc)
  .LBB0_6:
  \tjmp\tb@PLT (esc)
  .Lfunc_end0:
  .size\tmasks, .Lfunc_end0-masks (esc)
  .text
  .globl\ttree (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttree,@function (esc)
  tree:
  \tcmpl\t$1000000, %edi (esc)
  \tjl\t.LBB1_4 (esc)
  \tcmpl\t$2000000000, %edi (esc)
  \tjl\t.LBB1_7 (esc)
  \tcmpl\t$2000000000, %edi (esc)
  \tjne\t.LBB1_10 (esc)
  \tjmp\td@PLT (esc)
  .LBB1_4:
  \tcmpl\t$7, %edi (esc)
  \tjl\t.LBB1_9 (esc)
  \tcmpl\t$7, %edi (esc)
  \tjne\t.LBB1_10 (esc)
  \tjmp\tb@PLT (esc)
  .LBB1_7:
  \tcmpl\t$1000000, %edi (esc)
  \tjne\t.LBB1_10 (esc)
  \tjmp\tc@PLT (esc)
  .LBB1_9:
  \tcmpl\t$4294867296, %edi (esc)
  \tje\t.LBB1_11 (esc)
  .LBB1_10:
  \tretq (esc)
  .LBB1_11:
  \tjmp\ta@PLT (esc)
  .Lfunc_end1:
  .size\ttree, .Lfunc_end1-tree (esc)
  .text
  .globl\tnarrow (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnarrow,@function (esc)
  narrow:
  \tmovsbl\t%dil, %edi (esc)
  \tcmpl\t$4294967293, %edi (esc)
  \tjl\t.LBB2_4 (esc)
  \tcmpl\t$100, %edi (esc)
  \tjl\t.LBB2_6 (esc)
  \tcmpl\t$100, %edi (esc)
  \tjne\t.LBB2_5 (esc)
  \tjmp\tc@PLT (esc)
  .LBB2_4:
  \tcmpl\t$4294967168, %edi (esc)
  \tje\t.LBB2_8 (esc)
  .LBB2_5:
  \tretq (esc)
  .LBB2_6:
  \taddl\t$3, %edi (esc)
  \tcmpl\t$1, %edi (esc)
  \tja\t.LBB2_5 (esc)
  \tjmp\tb@PLT (esc)
  .LBB2_8:
  \tjmp\ta@PLT (esc)
  .Lfunc_end2:
  .size\tnarrow, .Lfunc_end2-narrow (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
