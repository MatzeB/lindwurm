Keep: emission expands compound equality/parity JCC conditions into jumps.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --function=br_oeq --function=br_une -o - ${TESTDIR}/fcmp_branch.ll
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
  .section\t.note.GNU-stack,"",@progbits (esc)
