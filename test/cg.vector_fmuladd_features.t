  $ PATH=${TESTDIR}/..:$PATH

Vector llvm.fmuladd with and without FMA: packed where SSE2 has the width,
lane by lane where the policy scalarizes.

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
  \tvmovsd\t24(%rdi), %xmm0 (esc)
  \tvmovsd\t24(%rsi), %xmm1 (esc)
  \tvfmadd213sd\t24(%rdx), %xmm1, %xmm0 (esc)
  \tvmovsd\t16(%rdi), %xmm1 (esc)
  \tvmovsd\t16(%rsi), %xmm2 (esc)
  \tvfmadd213sd\t16(%rdx), %xmm2, %xmm1 (esc)
  \tvmovsd\t8(%rdi), %xmm2 (esc)
  \tvmovsd\t8(%rsi), %xmm3 (esc)
  \tvfmadd213sd\t8(%rdx), %xmm3, %xmm2 (esc)
  \tvmovsd\t(%rdi), %xmm3 (esc)
  \tvmovsd\t(%rsi), %xmm4 (esc)
  \tvfmadd213sd\t(%rdx), %xmm4, %xmm3 (esc)
  \tvmovsd\t%xmm3, (%rcx) (esc)
  \tvmovsd\t%xmm2, 8(%rcx) (esc)
  \tvmovsd\t%xmm1, 16(%rcx) (esc)
  \tvmovsd\t%xmm0, 24(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tv4f64_fma, .Lfunc_end1-v4f64_fma (esc)
  .text
  .globl\tv8f32_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv8f32_fma,@function (esc)
  v8f32_fma:
  \tvmovss\t28(%rdi), %xmm0 (esc)
  \tvmovss\t28(%rsi), %xmm1 (esc)
  \tvfmadd213ss\t28(%rdx), %xmm1, %xmm0 (esc)
  \tvmovss\t24(%rdi), %xmm1 (esc)
  \tvmovss\t24(%rsi), %xmm2 (esc)
  \tvfmadd213ss\t24(%rdx), %xmm2, %xmm1 (esc)
  \tvmovss\t20(%rdi), %xmm2 (esc)
  \tvmovss\t20(%rsi), %xmm3 (esc)
  \tvfmadd213ss\t20(%rdx), %xmm3, %xmm2 (esc)
  \tvmovss\t16(%rdi), %xmm3 (esc)
  \tvmovss\t16(%rsi), %xmm4 (esc)
  \tvfmadd213ss\t16(%rdx), %xmm4, %xmm3 (esc)
  \tvmovss\t12(%rdi), %xmm4 (esc)
  \tvmovss\t12(%rsi), %xmm5 (esc)
  \tvfmadd213ss\t12(%rdx), %xmm5, %xmm4 (esc)
  \tvmovss\t8(%rdi), %xmm5 (esc)
  \tvmovss\t8(%rsi), %xmm6 (esc)
  \tvfmadd213ss\t8(%rdx), %xmm6, %xmm5 (esc)
  \tvmovss\t4(%rdi), %xmm6 (esc)
  \tvmovss\t4(%rsi), %xmm7 (esc)
  \tvfmadd213ss\t4(%rdx), %xmm7, %xmm6 (esc)
  \tvmovss\t(%rdi), %xmm7 (esc)
  \tvmovss\t(%rsi), %xmm8 (esc)
  \tvfmadd213ss\t(%rdx), %xmm8, %xmm7 (esc)
  \tvmovss\t%xmm7, (%rcx) (esc)
  \tvmovss\t%xmm6, 4(%rcx) (esc)
  \tvmovss\t%xmm5, 8(%rcx) (esc)
  \tvmovss\t%xmm4, 12(%rcx) (esc)
  \tvmovss\t%xmm3, 16(%rcx) (esc)
  \tvmovss\t%xmm2, 20(%rcx) (esc)
  \tvmovss\t%xmm1, 24(%rcx) (esc)
  \tvmovss\t%xmm0, 28(%rcx) (esc)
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
  \tmovsd\t24(%rdi), %xmm0 (esc)
  \tmulsd\t24(%rsi), %xmm0 (esc)
  \taddsd\t24(%rdx), %xmm0 (esc)
  \tmovsd\t16(%rdi), %xmm1 (esc)
  \tmulsd\t16(%rsi), %xmm1 (esc)
  \taddsd\t16(%rdx), %xmm1 (esc)
  \tmovsd\t8(%rdi), %xmm2 (esc)
  \tmulsd\t8(%rsi), %xmm2 (esc)
  \taddsd\t8(%rdx), %xmm2 (esc)
  \tmovsd\t(%rdi), %xmm3 (esc)
  \tmulsd\t(%rsi), %xmm3 (esc)
  \taddsd\t(%rdx), %xmm3 (esc)
  \tmovsd\t%xmm3, (%rcx) (esc)
  \tmovsd\t%xmm2, 8(%rcx) (esc)
  \tmovsd\t%xmm1, 16(%rcx) (esc)
  \tmovsd\t%xmm0, 24(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tv4f64_nofma, .Lfunc_end4-v4f64_nofma (esc)
  .text
  .globl\tv8f32_nofma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv8f32_nofma,@function (esc)
  v8f32_nofma:
  \tmovss\t28(%rdi), %xmm0 (esc)
  \tmulss\t28(%rsi), %xmm0 (esc)
  \taddss\t28(%rdx), %xmm0 (esc)
  \tmovss\t24(%rdi), %xmm1 (esc)
  \tmulss\t24(%rsi), %xmm1 (esc)
  \taddss\t24(%rdx), %xmm1 (esc)
  \tmovss\t20(%rdi), %xmm2 (esc)
  \tmulss\t20(%rsi), %xmm2 (esc)
  \taddss\t20(%rdx), %xmm2 (esc)
  \tmovss\t16(%rdi), %xmm3 (esc)
  \tmulss\t16(%rsi), %xmm3 (esc)
  \taddss\t16(%rdx), %xmm3 (esc)
  \tmovss\t12(%rdi), %xmm4 (esc)
  \tmulss\t12(%rsi), %xmm4 (esc)
  \taddss\t12(%rdx), %xmm4 (esc)
  \tmovss\t8(%rdi), %xmm5 (esc)
  \tmulss\t8(%rsi), %xmm5 (esc)
  \taddss\t8(%rdx), %xmm5 (esc)
  \tmovss\t4(%rdi), %xmm6 (esc)
  \tmulss\t4(%rsi), %xmm6 (esc)
  \taddss\t4(%rdx), %xmm6 (esc)
  \tmovss\t(%rdi), %xmm7 (esc)
  \tmulss\t(%rsi), %xmm7 (esc)
  \taddss\t(%rdx), %xmm7 (esc)
  \tmovss\t%xmm7, (%rcx) (esc)
  \tmovss\t%xmm6, 4(%rcx) (esc)
  \tmovss\t%xmm5, 8(%rcx) (esc)
  \tmovss\t%xmm4, 12(%rcx) (esc)
  \tmovss\t%xmm3, 16(%rcx) (esc)
  \tmovss\t%xmm2, 20(%rcx) (esc)
  \tmovss\t%xmm1, 24(%rcx) (esc)
  \tmovss\t%xmm0, 28(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tv8f32_nofma, .Lfunc_end5-v8f32_nofma (esc)
  .text
  .globl\tv2f64_scalarized_fma (esc)
  .p2align\t4, 0x90 (esc)
  .type\tv2f64_scalarized_fma,@function (esc)
  v2f64_scalarized_fma:
  \tvmovsd\t8(%rdi), %xmm0 (esc)
  \tvmovsd\t(%rdi), %xmm1 (esc)
  \tvmovsd\t8(%rsi), %xmm2 (esc)
  \tvfmadd213sd\t8(%rdx), %xmm2, %xmm0 (esc)
  \tvmovsd\t(%rsi), %xmm2 (esc)
  \tvfmadd213sd\t(%rdx), %xmm2, %xmm1 (esc)
  \tvmovsd\t%xmm1, (%rcx) (esc)
  \tvmovsd\t%xmm0, 8(%rcx) (esc)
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
