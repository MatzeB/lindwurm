Nonnegative promises permit signed conversions. Full-range unsigned i32
first zero-extends to i64; high-bit-set i64 uses the sticky low bit while
halving and doubles the converted value, preserving rounding at boundaries.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o conversions.s ${TESTDIR}/fp_conversion_nneg.ll
  $ sed '/^main:/,$d' conversions.s
  .text
  .globl\tnneg_i32_float (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnneg_i32_float,@function (esc)
  nneg_i32_float:
  \tcvtsi2ss\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnneg_i32_float, .Lfunc_end0-nneg_i32_float (esc)
  .text
  .globl\tnneg_i32_double (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnneg_i32_double,@function (esc)
  nneg_i32_double:
  \tcvtsi2sd\t%edi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tnneg_i32_double, .Lfunc_end1-nneg_i32_double (esc)
  .text
  .globl\tnneg_i64_float (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnneg_i64_float,@function (esc)
  nneg_i64_float:
  \tcvtsi2ss\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tnneg_i64_float, .Lfunc_end2-nneg_i64_float (esc)
  .text
  .globl\tnneg_i64_double (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnneg_i64_double,@function (esc)
  nneg_i64_double:
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tnneg_i64_double, .Lfunc_end3-nneg_i64_double (esc)
  .text
  .globl\tunsigned_i32_float (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunsigned_i32_float,@function (esc)
  unsigned_i32_float:
  \tmovl\t%edi, %edi (esc)
  \tcvtsi2ss\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tunsigned_i32_float, .Lfunc_end4-unsigned_i32_float (esc)
  .text
  .globl\tunsigned_i32_double (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunsigned_i32_double,@function (esc)
  unsigned_i32_double:
  \tmovl\t%edi, %edi (esc)
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tunsigned_i32_double, .Lfunc_end5-unsigned_i32_double (esc)
  .text
  .globl\tunsigned_i64_float (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunsigned_i64_float,@function (esc)
  unsigned_i64_float:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$1, %rax (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tandq\t$1, %rcx (esc)
  \torq\t%rcx, %rax (esc)
  \tcvtsi2ss\t%rax, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \taddss\t%xmm0, %xmm1 (esc)
  \tmovd\t%xmm1, %eax (esc)
  \ttestq\t%rdi, %rdi (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tcvtsi2ss\t%rdi, %xmm0 (esc)
  \tmovd\t%xmm0, %ecx (esc)
  \tcmovsl\t%eax, %ecx (esc)
  \tmovd\t%ecx, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tunsigned_i64_float, .Lfunc_end6-unsigned_i64_float (esc)
  .text
  .globl\tunsigned_i64_double (esc)
  .p2align\t4, 0x90 (esc)
  .type\tunsigned_i64_double,@function (esc)
  unsigned_i64_double:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$1, %rax (esc)
  \tmovq\t%rdi, %rcx (esc)
  \tandq\t$1, %rcx (esc)
  \torq\t%rcx, %rax (esc)
  \tcvtsi2sd\t%rax, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \taddsd\t%xmm0, %xmm1 (esc)
  \tmovq\t%xmm1, %rax (esc)
  \ttestq\t%rdi, %rdi (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tmovq\t%xmm0, %rcx (esc)
  \tcmovsq\t%rax, %rcx (esc)
  \tmovq\t%rcx, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tunsigned_i64_double, .Lfunc_end7-unsigned_i64_double (esc)
  .text
  .globl\textended_i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\textended_i32,@function (esc)
  extended_i32:
  \tmovl\t%edi, %edi (esc)
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\textended_i32, .Lfunc_end8-extended_i32 (esc)
  .text
  .globl\tmasked_i64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmasked_i64,@function (esc)
  masked_i64:
  \tandq\t$2147483647, %rdi (esc)
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tmasked_i64, .Lfunc_end9-masked_i64 (esc)
  .text
  .globl\tmain (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmain,@function (esc)
