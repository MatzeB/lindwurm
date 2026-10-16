Keep: pool encodings/symbols and recreated operands in final assembly.

Constants recreated after a call retain their values: the bound 1e6 is loaded
into XMM1 after clobber, and each loop iteration computes x*0.5+1.25+i/3.
The constant-pool encodings must match those operands. Scale has its own
single-precision pool and computes x*0.5+3 (5 becomes 5.5).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/constant_pool.ll
  .text
  .globl\tseries (esc)
  .p2align\t4, 0x90 (esc)
  .type\tseries,@function (esc)
  series:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tcallq\tclobber@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tdecq\t%rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tmovsd\t.Lconst.series.f64.412e848000000000(%rip), %xmm1 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmulsd\t.Lconst.series.f64.3fe0000000000000(%rip), %xmm0 (esc)
  \taddsd\t.Lconst.series.f64.3ff4000000000000(%rip), %xmm0 (esc)
  \txorps\t%xmm2, %xmm2 (esc)
  \tcvtsi2sd\t%rcx, %xmm2 (esc)
  \tdivsd\t.Lconst.series.f64.4008000000000000(%rip), %xmm2 (esc)
  \taddsd\t%xmm2, %xmm0 (esc)
  \tcmpq\t%rcx, %rax (esc)
  \tje\t.LBB0_3 (esc)
  \tincq\t%rcx (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tja\t.LBB0_1 (esc)
  .LBB0_3:
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tseries, .Lfunc_end0-series (esc)
  \t.cfi_endproc (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.series.f64.412e848000000000,@object (esc)
  .Lconst.series.f64.412e848000000000:
  \t.quad\t4696837146684686336 (esc)
  .size\t.Lconst.series.f64.412e848000000000, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.series.f64.4008000000000000,@object (esc)
  .Lconst.series.f64.4008000000000000:
  \t.quad\t4613937818241073152 (esc)
  .size\t.Lconst.series.f64.4008000000000000, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.series.f64.3ff4000000000000,@object (esc)
  .Lconst.series.f64.3ff4000000000000:
  \t.quad\t4608308318706860032 (esc)
  .size\t.Lconst.series.f64.3ff4000000000000, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.series.f64.3fe0000000000000,@object (esc)
  .Lconst.series.f64.3fe0000000000000:
  \t.quad\t4602678819172646912 (esc)
  .size\t.Lconst.series.f64.3fe0000000000000, 8 (esc)
  .text
  .globl\tscale (esc)
  .p2align\t4, 0x90 (esc)
  .type\tscale,@function (esc)
  scale:
  \t.cfi_startproc (esc)
  \tmulss\t.Lconst.scale.f32.3f000000(%rip), %xmm0 (esc)
  \taddss\t.Lconst.scale.f32.40400000(%rip), %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tscale, .Lfunc_end1-scale (esc)
  \t.cfi_endproc (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .type\t.Lconst.scale.f32.40400000,@object (esc)
  .Lconst.scale.f32.40400000:
  \t.long\t1077936128 (esc)
  .size\t.Lconst.scale.f32.40400000, 4 (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .type\t.Lconst.scale.f32.3f000000,@object (esc)
  .Lconst.scale.f32.3f000000:
  \t.long\t1056964608 (esc)
  .size\t.Lconst.scale.f32.3f000000, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
