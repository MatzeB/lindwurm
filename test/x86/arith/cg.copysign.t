llvm.copysign of float and double: andps clears the magnitude's sign and
keeps the sign alone, orps joins them (doc/x86_isel.md, "Arithmetic").

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/copysign.ll
  .text
  .globl\tcopysign_float (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcopysign_float,@function (esc)
  copysign_float:
  \t.cfi_startproc (esc)
  \tmovss\t.Lconst.copysign_float.f32.7fffffff(%rip), %xmm2 (esc)
  \tandps\t%xmm2, %xmm0 (esc)
  \tmovss\t.Lconst.copysign_float.f32.80000000(%rip), %xmm2 (esc)
  \tandps\t%xmm2, %xmm1 (esc)
  \torps\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tcopysign_float, .Lfunc_end0-copysign_float (esc)
  \t.cfi_endproc (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .type\t.Lconst.copysign_float.f32.7fffffff,@object (esc)
  .Lconst.copysign_float.f32.7fffffff:
  \t.long\t2147483647 (esc)
  .size\t.Lconst.copysign_float.f32.7fffffff, 4 (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .type\t.Lconst.copysign_float.f32.80000000,@object (esc)
  .Lconst.copysign_float.f32.80000000:
  \t.long\t2147483648 (esc)
  .size\t.Lconst.copysign_float.f32.80000000, 4 (esc)
  .text
  .globl\tcopysign_double (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcopysign_double,@function (esc)
  copysign_double:
  \t.cfi_startproc (esc)
  \tmovsd\t.Lconst.copysign_double.f64.7fffffffffffffff(%rip), %xmm2 (esc)
  \tandps\t%xmm2, %xmm0 (esc)
  \tmovsd\t.Lconst.copysign_double.f64.8000000000000000(%rip), %xmm2 (esc)
  \tandps\t%xmm2, %xmm1 (esc)
  \torps\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tcopysign_double, .Lfunc_end1-copysign_double (esc)
  \t.cfi_endproc (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.copysign_double.f64.7fffffffffffffff,@object (esc)
  .Lconst.copysign_double.f64.7fffffffffffffff:
  \t.quad\t9223372036854775807 (esc)
  .size\t.Lconst.copysign_double.f64.7fffffffffffffff, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.copysign_double.f64.8000000000000000,@object (esc)
  .Lconst.copysign_double.f64.8000000000000000:
  \t.quad\t9223372036854775808 (esc)
  .size\t.Lconst.copysign_double.f64.8000000000000000, 8 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
