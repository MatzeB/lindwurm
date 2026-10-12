Fixed incoming RCX is copied before installing the shift count, and RDX before
division clears it. Integer and XMM argument permutations preserve the original
first input for both duplicated destinations before overwriting its register.
For preserve_then_spill the stack store must read the original RCX before the
shift-count move; the reload after mix adds that original value to the result.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o - ${TESTDIR}/regalloc_preserve.ll
  .text
  .globl\tpreserve_rcx (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpreserve_rcx,@function (esc)
  preserve_rcx:
  \tmovq\t%rcx, %rax (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tshlq\t%cl, %rdi (esc)
  \taddq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpreserve_rcx, .Lfunc_end0-preserve_rcx (esc)
  .text
  .globl\tpreserve_rdx (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpreserve_rdx,@function (esc)
  preserve_rdx:
  \tmovq\t%rdx, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tdivq\t%rsi (esc)
  \taddq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tpreserve_rdx, .Lfunc_end1-preserve_rdx (esc)
  .text
  .globl\tpermute (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpermute,@function (esc)
  permute:
  \tmovq\t%rdi, %rcx (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tmovq\t%rcx, %rsi (esc)
  \tmovq\t%rcx, %rdx (esc)
  \tjmp\tmix@PLT (esc)
  .Lfunc_end2:
  .size\tpermute, .Lfunc_end2-permute (esc)
  .text
  .globl\tpermute_fp (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpermute_fp,@function (esc)
  permute_fp:
  \tmovaps\t%xmm0, %xmm3 (esc)
  \tmovaps\t%xmm1, %xmm0 (esc)
  \tmovaps\t%xmm3, %xmm1 (esc)
  \tmovaps\t%xmm3, %xmm2 (esc)
  \tjmp\tmix_fp@PLT (esc)
  .Lfunc_end3:
  .size\tpermute_fp, .Lfunc_end3-permute_fp (esc)
  .text
  .globl\tpreserve_then_spill (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpreserve_then_spill,@function (esc)
  preserve_then_spill:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rcx, (%rsp) (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tshlq\t%cl, %rdi (esc)
  \tmovl\t$2, %esi (esc)
  \tmovl\t$3, %edx (esc)
  \tcallq\tmix@PLT (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \taddq\t%rcx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tpreserve_then_spill, .Lfunc_end4-preserve_then_spill (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
