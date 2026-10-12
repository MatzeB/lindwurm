  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc -o - ${TESTDIR}/fma_hoist.ll
  .text
  .globl\tpair (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpair,@function (esc)
  pair:
  \tvmovaps\t%xmm0, %xmm2 (esc)
  \tvfnmadd213sd\t(%rdi), %xmm1, %xmm2 (esc)
  \tvmovddup\t%xmm0, %xmm0 (esc)
  \tvmovddup\t%xmm1, %xmm1 (esc)
  \tvfmadd213pd\t(%rsi), %xmm1, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rsi) (esc)
  \tvmovsd\t%xmm2, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpair, .Lfunc_end0-pair (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
