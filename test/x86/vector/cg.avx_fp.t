  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o avx.s ${TESTDIR}/avx_fp.ll
  $ sed '/^main:/,$d' avx.s
  .text
  .globl\tarithmetic_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tarithmetic_ss,@function (esc)
  arithmetic_ss:
  \tvmulss\t%xmm1, %xmm0, %xmm2 (esc)
  \tvaddss\t%xmm1, %xmm0, %xmm0 (esc)
  \tvsubss\t%xmm1, %xmm0, %xmm0 (esc)
  \tvdivss\t%xmm0, %xmm2, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tarithmetic_ss, .Lfunc_end0-arithmetic_ss (esc)
  .text
  .globl\tsqrt_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsqrt_ss,@function (esc)
  sqrt_ss:
  \tvsqrtss\t%xmm0, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tsqrt_ss, .Lfunc_end1-sqrt_ss (esc)
  .text
  .globl\tmemory_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmemory_ss,@function (esc)
  memory_ss:
  \tvaddss\t(%rdi), %xmm0, %xmm0 (esc)
  \tvmovss\t%xmm0, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tmemory_ss, .Lfunc_end2-memory_ss (esc)
  .text
  .globl\tcompare_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcompare_ss,@function (esc)
  compare_ss:
  \tvmovss\t(%rdi), %xmm1 (esc)
  \txorl\t%eax, %eax (esc)
  \tvucomiss\t%xmm0, %xmm1 (esc)
  \tseta\t%al (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tcompare_ss, .Lfunc_end3-compare_ss (esc)
  .text
  .globl\tconvert_i32_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_i32_ss,@function (esc)
  convert_i32_ss:
  \tvxorps\t%xmm0, %xmm0, %xmm0 (esc)
  \tvcvtsi2ss\t%edi, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tconvert_i32_ss, .Lfunc_end4-convert_i32_ss (esc)
  .text
  .globl\tconvert_ss_i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_ss_i32,@function (esc)
  convert_ss_i32:
  \tvcvttss2si\t%xmm0, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tconvert_ss_i32, .Lfunc_end5-convert_ss_i32 (esc)
  .text
  .globl\tconvert_i64_ss (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_i64_ss,@function (esc)
  convert_i64_ss:
  \tvxorps\t%xmm0, %xmm0, %xmm0 (esc)
  \tvcvtsi2ss\t%rdi, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tconvert_i64_ss, .Lfunc_end6-convert_i64_ss (esc)
  .text
  .globl\tconvert_ss_i64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_ss_i64,@function (esc)
  convert_ss_i64:
  \tvcvttss2si\t%xmm0, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tconvert_ss_i64, .Lfunc_end7-convert_ss_i64 (esc)
  .text
  .globl\tarithmetic_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tarithmetic_sd,@function (esc)
  arithmetic_sd:
  \tvmulsd\t%xmm1, %xmm0, %xmm2 (esc)
  \tvaddsd\t%xmm1, %xmm0, %xmm0 (esc)
  \tvsubsd\t%xmm1, %xmm0, %xmm0 (esc)
  \tvdivsd\t%xmm0, %xmm2, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tarithmetic_sd, .Lfunc_end8-arithmetic_sd (esc)
  .text
  .globl\tsqrt_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsqrt_sd,@function (esc)
  sqrt_sd:
  \tvsqrtsd\t%xmm0, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tsqrt_sd, .Lfunc_end9-sqrt_sd (esc)
  .text
  .globl\tmemory_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmemory_sd,@function (esc)
  memory_sd:
  \tvaddsd\t(%rdi), %xmm0, %xmm0 (esc)
  \tvmovsd\t%xmm0, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\tmemory_sd, .Lfunc_end10-memory_sd (esc)
  .text
  .globl\tcompare_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcompare_sd,@function (esc)
  compare_sd:
  \tvmovsd\t(%rdi), %xmm1 (esc)
  \txorl\t%eax, %eax (esc)
  \tvucomisd\t%xmm0, %xmm1 (esc)
  \tseta\t%al (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\tcompare_sd, .Lfunc_end11-compare_sd (esc)
  .text
  .globl\tconvert_i32_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_i32_sd,@function (esc)
  convert_i32_sd:
  \tvxorps\t%xmm0, %xmm0, %xmm0 (esc)
  \tvcvtsi2sd\t%edi, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end12:
  .size\tconvert_i32_sd, .Lfunc_end12-convert_i32_sd (esc)
  .text
  .globl\tconvert_sd_i32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_sd_i32,@function (esc)
  convert_sd_i32:
  \tvcvttsd2si\t%xmm0, %eax (esc)
  \tretq (esc)
  .Lfunc_end13:
  .size\tconvert_sd_i32, .Lfunc_end13-convert_sd_i32 (esc)
  .text
  .globl\tconvert_i64_sd (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_i64_sd,@function (esc)
  convert_i64_sd:
  \tvxorps\t%xmm0, %xmm0, %xmm0 (esc)
  \tvcvtsi2sd\t%rdi, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end14:
  .size\tconvert_i64_sd, .Lfunc_end14-convert_i64_sd (esc)
  .text
  .globl\tconvert_sd_i64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_sd_i64,@function (esc)
  convert_sd_i64:
  \tvcvttsd2si\t%xmm0, %rax (esc)
  \tretq (esc)
  .Lfunc_end15:
  .size\tconvert_sd_i64, .Lfunc_end15-convert_sd_i64 (esc)
  .text
  .globl\textend (esc)
  .p2align\t4, 0x90 (esc)
  .type\textend,@function (esc)
  extend:
  \tvcvtss2sd\t%xmm0, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end16:
  .size\textend, .Lfunc_end16-extend (esc)
  .text
  .globl\ttruncate (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttruncate,@function (esc)
  truncate:
  \tvcvtsd2ss\t%xmm0, %xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end17:
  .size\ttruncate, .Lfunc_end17-truncate (esc)
  .text
  .globl\tnegate_bits (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnegate_bits,@function (esc)
  negate_bits:
  \tvmovq\t%rdi, %xmm0 (esc)
  \tvmovsd\t.Lconst.negate_bits.f64.8000000000000000(%rip), %xmm1 (esc)
  \tvxorps\t%xmm1, %xmm0, %xmm0 (esc)
  \tvmovq\t%xmm0, %rax (esc)
  \tretq (esc)
  .Lfunc_end18:
  .size\tnegate_bits, .Lfunc_end18-negate_bits (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.negate_bits.f64.8000000000000000,@object (esc)
  .Lconst.negate_bits.f64.8000000000000000:
  \t.quad\t9223372036854775808 (esc)
  .size\t.Lconst.negate_bits.f64.8000000000000000, 8 (esc)
  .text
  .globl\tlegacy (esc)
  .p2align\t4, 0x90 (esc)
  .type\tlegacy,@function (esc)
  legacy:
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tmulsd\t%xmm1, %xmm2 (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \tsubsd\t%xmm0, %xmm2 (esc)
  \tmovaps\t%xmm2, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end19:
  .size\tlegacy, .Lfunc_end19-legacy (esc)
  .text
  .globl\tfma_cpu (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfma_cpu,@function (esc)
  fma_cpu:
  \tvfmadd213sd\t%xmm2, %xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end20:
  .size\tfma_cpu, .Lfunc_end20-fma_cpu (esc)
  .text
  .globl\tfma_disabled (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfma_disabled,@function (esc)
  fma_disabled:
  \tmulsd\t%xmm1, %xmm0 (esc)
  \taddsd\t%xmm2, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end21:
  .size\tfma_disabled, .Lfunc_end21-fma_disabled (esc)
  .text
  .globl\tacross_call (esc)
  .p2align\t4, 0x90 (esc)
  .type\tacross_call,@function (esc)
  across_call:
  \tsubq\t$24, %rsp (esc)
  \tvmulsd\t%xmm1, %xmm0, %xmm2 (esc)
  \tvmovups\t%xmm2, (%rsp) (esc)
  \tcallq\tarithmetic_sd@PLT (esc)
  \tvmovups\t(%rsp), %xmm1 (esc)
  \tvaddsd\t%xmm0, %xmm1, %xmm0 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end22:
  .size\tacross_call, .Lfunc_end22-across_call (esc)
  .text
  .globl\tmain (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmain,@function (esc)

The same vector graphs with AVX enabled and AVX2 disabled must use 128-bit VEX forms.
Unsigned conversion still needs its high-half correction; multiplication
still builds odd/even dword products; pointer shuffles spill full vectors
across calls. Record those sequences for each former execution fixture.

  $ for name in vector_conversions vector_fp_casts vector_bitcasts vector_integers vector_pointers; do
  >   sed 's/+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma/+avx,-avx2,-fma/' ${TESTDIR}/${name}.ll > ${name}.ll
  >   cg_test.py -o ${name}.s ${name}.ll || exit 1
  > done
  $ sed -n '/^signed_pair:/,/^\.Lfunc_end/p; /^loop_pair:/,/^\.Lfunc_end/p' vector_conversions.s
  signed_pair:
  \tvmovsd\t(%rdi), %xmm0 (esc)
  \tvcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  loop_pair:
  \tmovl\t$6, %eax (esc)
  \tvmovups\t.Lconst.loop_pair.v128.000000000000000000000000fffffffd(%rip), %xmm0 (esc)
  \tvmovups\t.Lconst.loop_pair.v128.00000000000000000000000100000001(%rip), %xmm1 (esc)
  \tjmp\t.LBB2_2 (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tvpaddd\t%xmm1, %xmm0, %xmm0 (esc)
  .LBB2_2:
  \tdecl\t%eax (esc)
  \tjne\t.LBB2_1 (esc)
  \tvcvtdq2pd\t%xmm0, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  $ sed -n '/^unsigned4:/,/^\.Lfunc_end/p; /^toui4:/,/^\.Lfunc_end/p; /^narrow2:/,/^\.Lfunc_end/p' vector_fp_casts.s
  unsigned4:
  \tvmovups\t.Lunsigned4.in(%rip), %xmm0 (esc)
  \tvandps\t.Lconst.unsigned4.v128.0000ffff0000ffff0000ffff0000ffff(%rip), %xmm0, %xmm1 (esc)
  \tvcvtdq2ps\t%xmm1, %xmm1 (esc)
  \tvpsrld\t$16, %xmm0, %xmm0 (esc)
  \tvcvtdq2ps\t%xmm0, %xmm0 (esc)
  \tvmulps\t.Lconst.unsigned4.v128.47800000478000004780000047800000(%rip), %xmm0, %xmm0 (esc)
  \tvaddps\t%xmm0, %xmm1, %xmm1 (esc)
  \tvpsrldq\t$4, %xmm1, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t$1333788672, %eax (esc)
  \tsete\t%cl (esc)
  \tvmovd\t%xmm1, %eax (esc)
  \tcmpl\t$1325400065, %eax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tandl\t%ecx, %eax (esc)
  \tvpsrldq\t$8, %xmm1, %xmm0 (esc)
  \tvmovd\t%xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$1325400065, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpsrldq\t$12, %xmm1, %xmm1 (esc)
  \tvmovd\t%xmm1, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$1266679808, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end11:
  toui4:
  \tvmovups\t.Ltoui4.in(%rip), %xmm0 (esc)
  \tvcvttss2si\t%xmm0, %rax (esc)
  \tvmovq\t%rax, %xmm1 (esc)
  \tvmovups\t.Lconst.toui4.v128.000000000000000000000000ffffffff(%rip), %xmm2 (esc)
  \tvandps\t%xmm2, %xmm1, %xmm1 (esc)
  \tvxorps\t%xmm3, %xmm3, %xmm3 (esc)
  \tvorps\t%xmm1, %xmm3, %xmm3 (esc)
  \tvpsrldq\t$4, %xmm0, %xmm1 (esc)
  \tvcvttss2si\t%xmm1, %rax (esc)
  \tvmovq\t%rax, %xmm1 (esc)
  \tvandps\t%xmm2, %xmm1, %xmm1 (esc)
  \tvpslldq\t$4, %xmm1, %xmm1 (esc)
  \tvorps\t%xmm1, %xmm3, %xmm3 (esc)
  \tvpsrldq\t$8, %xmm0, %xmm1 (esc)
  \tvcvttss2si\t%xmm1, %rax (esc)
  \tvmovq\t%rax, %xmm1 (esc)
  \tvandps\t%xmm2, %xmm1, %xmm1 (esc)
  \tvpslldq\t$8, %xmm1, %xmm1 (esc)
  \tvorps\t%xmm1, %xmm3, %xmm3 (esc)
  \tvpsrldq\t$12, %xmm0, %xmm0 (esc)
  \tvcvttss2si\t%xmm0, %rax (esc)
  \tvmovq\t%rax, %xmm0 (esc)
  \tvandps\t%xmm2, %xmm0, %xmm0 (esc)
  \tvpslldq\t$12, %xmm0, %xmm0 (esc)
  \tvorps\t%xmm0, %xmm3, %xmm3 (esc)
  \tvmovd\t%xmm3, %eax (esc)
  \tcmpl\t$4294967040, %eax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tvpextrd\t$1, %xmm3, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$2147483648, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$2, %xmm3, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \ttestl\t%ecx, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$3, %xmm3, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$17, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  narrow2:
  \tvmovups\t.Lnarrow2.in(%rip), %xmm0 (esc)
  \tvcvtpd2ps\t%xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t$1065353216, %eax (esc)
  \tvpsrldq\t$4, %xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \tsete\t%cl (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$1065353218, %eax (esc)
  \tsete\t%dl (esc)
  \tmovq\t%rcx, %rax (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end24:
  $ sed -n '/^cast2:/,/^\.Lfunc_end/p; /^cast6:/,/^\.Lfunc_end/p' vector_bitcasts.s
  cast2:
  \tvmovsd\t.Lbits2(%rip), %xmm0 (esc)
  \tvmovq\t%xmm0, %rax (esc)
  \tmovabsq\t$9223372038998139717, %rcx (esc)
  \tcmpq\t%rcx, %rax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tmovq\t.Lbits2(%rip), %rcx (esc)
  \tvmovq\t%rcx, %xmm0 (esc)
  \tvmovd\t%xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$2143363909, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpsrldq\t$4, %xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$2147483648, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  cast6:
  \tvmovsd\t.Lbits6(%rip), %xmm0 (esc)
  \tvmovq\t%xmm0, %rax (esc)
  \tmovabsq\t$18410715278833951557, %rcx (esc)
  \tcmpq\t%rcx, %rax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tvmovd\t%xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$2143363909, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpsrldq\t$4, %xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$4286578688, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  $ sed -n '/^mul4:/,/^\.Lfunc_end/p; /^sext8_32:/,/^\.Lfunc_end/p; /^add4i32:/,/^\.Lfunc_end/p' vector_integers.s
  sext8_32:
  \tvmovss\t.Lsext8_32.in(%rip), %xmm0 (esc)
  \tvpmovsxbd\t%xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \tcmpl\t$4294967295, %eax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tvpextrd\t$1, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$4294967168, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$2, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$127, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$3, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \ttestl\t%ecx, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end8:
  mul4:
  \tvmovups\t.Lmul4.in(%rip), %xmm0 (esc)
  \tvpmulld\t.Lconst.mul4.v128.8765432100010001fedcba9800000011(%rip), %xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \tcmpl\t$4294967279, %eax (esc)
  \tmovl\t$0, %eax (esc)
  \tsete\t%al (esc)
  \tvpextrd\t$1, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$4275878552, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$2, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$1756124792, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tvpextrd\t$3, %xmm0, %ecx (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t$3716026913, %ecx (esc)
  \tsete\t%dl (esc)
  \tandl\t%edx, %eax (esc)
  \tretq (esc)
  .Lfunc_end17:
  add4i32:
  \tvmovups\t.Ladd4i32.in(%rip), %xmm0 (esc)
  \tvpsrldq\t$8, %xmm0, %xmm1 (esc)
  \tvpaddd\t%xmm1, %xmm0, %xmm0 (esc)
  \tvpsrldq\t$4, %xmm0, %xmm1 (esc)
  \tvpaddd\t%xmm1, %xmm0, %xmm0 (esc)
  \tvmovd\t%xmm0, %eax (esc)
  \tcmpl\t$78, %eax (esc)
  \tsete\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end52:
  $ sed -n '/^swap_loop:/,/^\.Lfunc_end/p; /^broadcast:/,/^\.Lfunc_end/p' vector_pointers.s
  swap_loop:
  \tpushq\t%r15 (esc)
  \tsubq\t$32, %rsp (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tvmovups\t(%rdi), %xmm0 (esc)
  \tmovq\t%rdx, %r15 (esc)
  \tjmp\t.LBB1_2 (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tvmovups\t16(%rsp), %xmm0 (esc)
  .LBB1_2:
  \tvshufpd\t$1, %xmm0, %xmm0, %xmm0 (esc)
  \tvmovups\t%xmm0, 16(%rsp) (esc)
  \tcallq\tclobber@PLT (esc)
  \tdecl\t%r15d (esc)
  \tjne\t.LBB1_1 (esc)
  \tvmovups\t16(%rsp), %xmm0 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tvmovups\t%xmm0, (%rax) (esc)
  \taddq\t$32, %rsp (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end1:
  broadcast:
  \tvmovq\t%rdi, %xmm0 (esc)
  \tvmovddup\t%xmm0, %xmm0 (esc)
  \tvmovups\t%xmm0, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end2:
