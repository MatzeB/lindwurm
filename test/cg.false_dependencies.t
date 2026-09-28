  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/false_dependencies.ll
  .text
  .globl\tconvert_counter (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_counter,@function (esc)
  convert_counter:
  \tmovsd\t.Lconst.convert_counter.f64.3fe0000000000000(%rip), %xmm0 (esc)
  \txorl\t%eax, %eax (esc)
  \txorps\t%xmm1, %xmm1 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \txorps\t%xmm2, %xmm2 (esc)
  \tcvtsi2sd\t%rax, %xmm2 (esc)
  \tmulsd\t%xmm0, %xmm2 (esc)
  \taddsd\t%xmm2, %xmm1 (esc)
  \tincq\t%rax (esc)
  \tcmpq\t%rax, %rdi (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovaps\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tconvert_counter, .Lfunc_end0-convert_counter (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.convert_counter.f64.3fe0000000000000,@object (esc)
  .Lconst.convert_counter.f64.3fe0000000000000:
  \t.quad\t4602678819172646912 (esc)
  .size\t.Lconst.convert_counter.f64.3fe0000000000000, 8 (esc)
  .text
  .globl\tconvert_after_multiply (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_after_multiply,@function (esc)
  convert_after_multiply:
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tmulsd\t%xmm0, %xmm1 (esc)
  \txorps\t%xmm0, %xmm0 (esc)
  \tcvtsi2sd\t%edi, %xmm0 (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tconvert_after_multiply, .Lfunc_end1-convert_after_multiply (esc)
  .text
  .globl\tsquare_root (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsquare_root,@function (esc)
  square_root:
  \tsqrtsd\t%xmm0, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsquare_root, .Lfunc_end2-square_root (esc)
  .text
  .globl\tconvert_at_entry (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconvert_at_entry,@function (esc)
  convert_at_entry:
  \tcvtsi2sd\t%rdi, %xmm0 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tconvert_at_entry, .Lfunc_end3-convert_at_entry (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
