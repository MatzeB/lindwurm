  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/regalloc_commute.ll
  .text
  .globl\thorner (esc)
  .p2align\t4, 0x90 (esc)
  .type\thorner,@function (esc)
  horner:
  \tmulsd\t%xmm0, %xmm3 (esc)
  \taddsd\t%xmm3, %xmm2 (esc)
  \tmulsd\t%xmm0, %xmm2 (esc)
  \taddsd\t%xmm2, %xmm1 (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\thorner, .Lfunc_end0-horner (esc)
  .text
  .globl\tand_live_first (esc)
  .p2align\t4, 0x90 (esc)
  .type\tand_live_first,@function (esc)
  and_live_first:
  \tandq\t%rdi, %rsi (esc)
  \txorq\t%rdi, %rsi (esc)
  \tmovq\t%rsi, (%rdx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tand_live_first, .Lfunc_end1-and_live_first (esc)
  .text
  .globl\tfma_square (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfma_square,@function (esc)
  fma_square:
  \tvaddss\t%xmm2, %xmm1, %xmm1 (esc)
  \tvfmadd231ss\t%xmm0, %xmm0, %xmm1 (esc)
  \tvaddss\t%xmm0, %xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tfma_square, .Lfunc_end2-fma_square (esc)
  .text
  .globl\thorner_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\thorner_fma,@function (esc)
  horner_fma:
  \tvmulsd\t%xmm0, %xmm0, %xmm0 (esc)
  \tvfmadd213sd\t%xmm3, %xmm0, %xmm4 (esc)
  \tvfmadd213sd\t%xmm2, %xmm0, %xmm4 (esc)
  \tvfmadd213sd\t%xmm1, %xmm0, %xmm4 (esc)
  \tvmulsd\t%xmm0, %xmm4, %xmm4 (esc)
  \tvaddsd\t%xmm1, %xmm4, %xmm4 (esc)
  \tvaddsd\t%xmm2, %xmm4, %xmm4 (esc)
  \tvaddsd\t%xmm3, %xmm4, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\thorner_fma, .Lfunc_end3-horner_fma (esc)
  .text
  .globl\tfma_square_packed (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfma_square_packed,@function (esc)
  fma_square_packed:
  \tvmovups\t(%rdi), %xmm0 (esc)
  \tvmovups\t(%rsi), %xmm1 (esc)
  \tvaddpd\t%xmm1, %xmm1, %xmm1 (esc)
  \tvfmadd231pd\t%xmm0, %xmm0, %xmm1 (esc)
  \tvaddpd\t%xmm0, %xmm1, %xmm1 (esc)
  \tvmovups\t%xmm1, (%rdx) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tfma_square_packed, .Lfunc_end4-fma_square_packed (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
