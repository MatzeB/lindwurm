  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/fused_negation.ll
  .text
  .globl\tnegated_factor (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnegated_factor,@function (esc)
  negated_factor:
  \tvmulsd\t%xmm0, %xmm3, %xmm0 (esc)
  \tvfnmadd213sd\t%xmm2, %xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnegated_factor, .Lfunc_end0-negated_factor (esc)
  .text
  .globl\tnegated_splat (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnegated_splat,@function (esc)
  negated_splat:
  \tvmulsd\t%xmm0, %xmm1, %xmm2 (esc)
  \tvfnmadd213sd\t%xmm0, %xmm1, %xmm2 (esc)
  \tvmovups\t(%rdi), %xmm1 (esc)
  \tvshufpd\t$0, %xmm0, %xmm0, %xmm0 (esc)
  \tvmulpd\t%xmm0, %xmm1, %xmm0 (esc)
  \tvfnmadd132pd\t(%rsi), %xmm1, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rdx) (esc)
  \tvmovsd\t%xmm2, 16(%rdx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tnegated_splat, .Lfunc_end1-negated_splat (esc)
  .text
  .globl\tother_use (esc)
  .p2align\t4, 0x90 (esc)
  .type\tother_use,@function (esc)
  other_use:
  \tvmulsd\t%xmm1, %xmm0, %xmm3 (esc)
  \tvfnmadd213sd\t%xmm2, %xmm1, %xmm3 (esc)
  \tvmovsd\t.Lconst.other_use.f64.8000000000000000(%rip), %xmm1 (esc)
  \tvxorps\t%xmm1, %xmm0, %xmm0 (esc)
  \tvmovsd\t%xmm0, (%rdi) (esc)
  \tvmovaps\t%xmm3, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tother_use, .Lfunc_end2-other_use (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.other_use.f64.8000000000000000,@object (esc)
  .Lconst.other_use.f64.8000000000000000:
  \t.quad\t9223372036854775808 (esc)
  .size\t.Lconst.other_use.f64.8000000000000000, 8 (esc)
  .text
  .globl\tno_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tno_fma,@function (esc)
  no_fma:
  \tmovsd\t.Lconst.no_fma.f64.8000000000000000(%rip), %xmm3 (esc)
  \txorps\t%xmm3, %xmm0 (esc)
  \tmulsd\t%xmm1, %xmm0 (esc)
  \tmulsd\t%xmm1, %xmm0 (esc)
  \taddsd\t%xmm2, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tno_fma, .Lfunc_end3-no_fma (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.no_fma.f64.8000000000000000,@object (esc)
  .Lconst.no_fma.f64.8000000000000000:
  \t.quad\t9223372036854775808 (esc)
  .size\t.Lconst.no_fma.f64.8000000000000000, 8 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
