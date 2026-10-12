  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/regalloc_fold_reload.ll
  .text
  .globl\tonce (esc)
  .p2align\t4, 0x90 (esc)
  .type\tonce,@function (esc)
  once:
  \tsubq\t$24, %rsp (esc)
  \tmovups\t%xmm0, (%rsp) (esc)
  \tcallq\tget@PLT (esc)
  \taddsd\t(%rsp), %xmm0 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tonce, .Lfunc_end0-once (esc)
  .text
  .globl\ttwice (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttwice,@function (esc)
  twice:
  \tsubq\t$24, %rsp (esc)
  \tmovups\t%xmm0, (%rsp) (esc)
  \tcallq\tget@PLT (esc)
  \tmovups\t(%rsp), %xmm1 (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \tmulsd\t%xmm1, %xmm0 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\ttwice, .Lfunc_end1-twice (esc)
  .text
  .globl\tfma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfma,@function (esc)
  fma:
  \tsubq\t$40, %rsp (esc)
  \tvmovups\t%xmm1, (%rsp) (esc)
  \tvmovups\t%xmm0, 16(%rsp) (esc)
  \tcallq\tget@PLT (esc)
  \tvmovaps\t%xmm0, %xmm1 (esc)
  \tvfmadd213sd\t(%rsp), %xmm0, %xmm1 (esc)
  \tvmovaps\t%xmm1, %xmm0 (esc)
  \tvfmadd132sd\t16(%rsp), %xmm1, %xmm0 (esc)
  \taddq\t$40, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tfma, .Lfunc_end2-fma (esc)
  .text
  .globl\tbit (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbit,@function (esc)
  bit:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tcallq\tuse@PLT (esc)
  \ttestb\t$1, (%rsp) (esc)
  \tjne\t.LBB3_2 (esc)
  \tmovl\t$2, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB3_2:
  \tmovl\t$1, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tbit, .Lfunc_end3-bit (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
