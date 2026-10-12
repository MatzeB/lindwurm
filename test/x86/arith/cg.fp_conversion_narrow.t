  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/fp_conversion_narrow.ll
  .text
  .globl\tfptosi_i8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfptosi_i8,@function (esc)
  fptosi_i8:
  \tcvttsd2si\t%xmm0, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfptosi_i8, .Lfunc_end0-fptosi_i8 (esc)
  .text
  .globl\tfptoui_i16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfptoui_i16,@function (esc)
  fptoui_i16:
  \tcvttss2si\t%xmm0, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tfptoui_i16, .Lfunc_end1-fptoui_i16 (esc)
  .text
  .globl\tsitofp_i8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsitofp_i8,@function (esc)
  sitofp_i8:
  \tmovsbl\t%dil, %edi (esc)
  \tcvtsi2sd\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsitofp_i8, .Lfunc_end2-sitofp_i8 (esc)
  .text
  .globl\tuitofp_i16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tuitofp_i16,@function (esc)
  uitofp_i16:
  \tmovzwl\t%di, %edi (esc)
  \tcvtsi2ss\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tuitofp_i16, .Lfunc_end3-uitofp_i16 (esc)
  .text
  .globl\tuitofp_i1 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tuitofp_i1,@function (esc)
  uitofp_i1:
  \tandl\t$1, %edi (esc)
  \tcvtsi2sd\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tuitofp_i1, .Lfunc_end4-uitofp_i1 (esc)
  .text
  .globl\tsitofp_i1 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsitofp_i1,@function (esc)
  sitofp_i1:
  \tshll\t$31, %edi (esc)
  \tsarl\t$31, %edi (esc)
  \tcvtsi2sd\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tsitofp_i1, .Lfunc_end5-sitofp_i1 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
