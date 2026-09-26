  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/poison.ll
  .text
  .globl\tunread_arguments (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunread_arguments,@function (esc)
  unread_arguments:
  \tjmp\tsink@PLT (esc)
  .Lfunc_end0:
  .size\tunread_arguments, .Lfunc_end0-unread_arguments (esc)
  .text
  .globl\tundef_on_an_edge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tundef_on_an_edge,@function (esc)
  undef_on_an_edge:
  \ttestb\t%dil, %dil (esc)
  \tjne\t.LBB1_2 (esc)
  .LBB1_1:
  \tretq (esc)
  .LBB1_2:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tjmp\t.LBB1_1 (esc)
  .Lfunc_end1:
  .size\tundef_on_an_edge, .Lfunc_end1-undef_on_an_edge (esc)
  .text
  .globl\tfrozen (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfrozen,@function (esc)
  frozen:
  \txorl\t%edi, %edi (esc)
  \tjmp\tuse@PLT (esc)
  .Lfunc_end2:
  .size\tfrozen, .Lfunc_end2-frozen (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
