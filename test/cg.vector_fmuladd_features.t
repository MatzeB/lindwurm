  $ PATH=${TESTDIR}/..:$PATH

Vector llvm.fmuladd with and without FMA: packed, in 128-bit pieces for
256-bit vectors.

  $ cg_test.py -o fmuladd.s ${TESTDIR}/vector_fmuladd_features.ll
  $ cat fmuladd.s
  .text
  .globl\tv2f64_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv2f64_fma,@function (esc)
  v2f64_fma:
  \tvmovups\t(%rdi), %xmm0 (esc)
  \tvmovups\t(%rsi), %xmm1 (esc)
  \tvfmadd213pd\t(%rdx), %xmm1, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rcx) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tv2f64_fma, .Lfunc_end0-v2f64_fma (esc)
  .text
  .globl\tv4f64_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv4f64_fma,@function (esc)
  v4f64_fma:
  \tvmovups\t16(%rdi), %xmm0 (esc)
  \tvmovups\t16(%rsi), %xmm1 (esc)
  \tvfmadd213pd\t16(%rdx), %xmm1, %xmm0 (esc)
  \tvmovups\t(%rdi), %xmm1 (esc)
  \tvmovups\t(%rsi), %xmm2 (esc)
  \tvfmadd213pd\t(%rdx), %xmm2, %xmm1 (esc)
  \tvmovups\t%xmm1, (%rcx) (esc)
  \tvmovups\t%xmm0, 16(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tv4f64_fma, .Lfunc_end1-v4f64_fma (esc)
  .text
  .globl\tv8f32_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv8f32_fma,@function (esc)
  v8f32_fma:
  \tvmovups\t16(%rdi), %xmm0 (esc)
  \tvmovups\t16(%rsi), %xmm1 (esc)
  \tvfmadd213ps\t16(%rdx), %xmm1, %xmm0 (esc)
  \tvmovups\t(%rdi), %xmm1 (esc)
  \tvmovups\t(%rsi), %xmm2 (esc)
  \tvfmadd213ps\t(%rdx), %xmm2, %xmm1 (esc)
  \tvmovups\t%xmm1, (%rcx) (esc)
  \tvmovups\t%xmm0, 16(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tv8f32_fma, .Lfunc_end2-v8f32_fma (esc)
  .text
  .globl\tv2f64_nofma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv2f64_nofma,@function (esc)
  v2f64_nofma:
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovups\t(%rsi), %xmm1 (esc)
  \tmulpd\t%xmm1, %xmm0 (esc)
  \tmovups\t(%rdx), %xmm1 (esc)
  \taddpd\t%xmm1, %xmm0 (esc)
  \tmovups\t%xmm0, (%rcx) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tv2f64_nofma, .Lfunc_end3-v2f64_nofma (esc)
  .text
  .globl\tv4f64_nofma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv4f64_nofma,@function (esc)
  v4f64_nofma:
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovups\t(%rdi), %xmm1 (esc)
  \tmovups\t16(%rsi), %xmm2 (esc)
  \tmulpd\t%xmm2, %xmm0 (esc)
  \tmovups\t(%rsi), %xmm2 (esc)
  \tmulpd\t%xmm2, %xmm1 (esc)
  \tmovups\t16(%rdx), %xmm2 (esc)
  \taddpd\t%xmm2, %xmm0 (esc)
  \tmovups\t(%rdx), %xmm2 (esc)
  \taddpd\t%xmm2, %xmm1 (esc)
  \tmovups\t%xmm1, (%rcx) (esc)
  \tmovups\t%xmm0, 16(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tv4f64_nofma, .Lfunc_end4-v4f64_nofma (esc)
  .text
  .globl\tv8f32_nofma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv8f32_nofma,@function (esc)
  v8f32_nofma:
  \tmovups\t16(%rdi), %xmm0 (esc)
  \tmovups\t(%rdi), %xmm1 (esc)
  \tmovups\t16(%rsi), %xmm2 (esc)
  \tmulps\t%xmm2, %xmm0 (esc)
  \tmovups\t(%rsi), %xmm2 (esc)
  \tmulps\t%xmm2, %xmm1 (esc)
  \tmovups\t16(%rdx), %xmm2 (esc)
  \taddps\t%xmm2, %xmm0 (esc)
  \tmovups\t(%rdx), %xmm2 (esc)
  \taddps\t%xmm2, %xmm1 (esc)
  \tmovups\t%xmm1, (%rcx) (esc)
  \tmovups\t%xmm0, 16(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tv8f32_nofma, .Lfunc_end5-v8f32_nofma (esc)
  .text
  .globl\tv2f64_scalarized_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv2f64_scalarized_fma,@function (esc)
  v2f64_scalarized_fma:
  \tvmovups\t(%rdi), %xmm0 (esc)
  \tvmovups\t(%rsi), %xmm1 (esc)
  \tvfmadd213pd\t(%rdx), %xmm1, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rcx) (esc)
  \tmovq\t(%r8), %rax (esc)
  \tmovabsq\t$12297829382473034411, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tmovq\t8(%r8), %rax (esc)
  \tshrq\t$1, %rdx (esc)
  \tmovq\t%rdx, (%r9) (esc)
  \taddq\t$1, %rax (esc)
  \tsbbq\t$0, %rax (esc)
  \tmovabsq\t$10540996613548315209, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tshrq\t$2, %rdx (esc)
  \tmovq\t%rdx, 8(%r9) (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tv2f64_scalarized_fma, .Lfunc_end6-v2f64_scalarized_fma (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

vector_fmuladd_features_check.ll runs them where the CPU has FMA and AVX2.

  $ cg_test.py -o check.s ${TESTDIR}/vector_fmuladd_features_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw fma /proc/cpuinfo && grep -qw avx2 /proc/cpuinfo; then
  >   cc -w -o fmuladd fmuladd.s check.s && ./fmuladd
  > fi

llvm.fma needs one rounding and is not expanded to a multiply and an add;
scalar llvm.fma has no lowering, so selection rejects it.

  $ PYTHON_COLORS=0 cg_test.py -o /dev/null ${TESTDIR}/vector_fma_rejected.ll 2>&1 | tail -1
  Exception: X86 ISel does not handle builtin llvm.fma.f64
