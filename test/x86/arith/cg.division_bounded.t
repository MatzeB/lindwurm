  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/division_bounded.ll
  .text
  .globl\trandom_step (esc)
  .p2align\t4, 0x90 (esc)
  .type\trandom_step,@function (esc)
  random_step:
  \tmovq\t%rdi, %rax (esc)
  \tmovabsq\t$4318579316753219217, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tshrq\t$15, %rdx (esc)
  \timulq\t$139968, %rdx, %rdx (esc)
  \tsubq\t%rdx, %rdi (esc)
  \timulq\t$3877, %rdi, %rdi (esc)
  \tleaq\t29573(%rdi), %rax (esc)
  \timulq\t$502748801, %rax, %rcx (esc)
  \tshrq\t$46, %rcx (esc)
  \timulq\t$139968, %rcx, %rcx (esc)
  \tsubq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\trandom_step, .Lfunc_end0-random_step (esc)
  .text
  .globl\tmasked (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmasked,@function (esc)
  masked:
  \tandq\t$1023, %rdi (esc)
  \timulq\t$205, %rdi, %rax (esc)
  \tshrq\t$11, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tmasked, .Lfunc_end1-masked (esc)
  .text
  .globl\tshifted (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshifted,@function (esc)
  shifted:
  \tshrl\t$20, %edi (esc)
  \timulq\t$2341, %rdi, %rax (esc)
  \tshrq\t$14, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tshifted, .Lfunc_end2-shifted (esc)
  .text
  .globl\tunbounded (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunbounded,@function (esc)
  unbounded:
  \tmovq\t%rdi, %rax (esc)
  \tmovabsq\t$14757395258967641293, %rcx (esc)
  \tmulq\t%rcx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tshrq\t$3, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tunbounded, .Lfunc_end3-unbounded (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
