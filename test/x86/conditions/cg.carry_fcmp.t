  $ PATH=${TESTDIR}/../../..:$PATH

Adding the outcome of a floating-point comparison whose outcome the carry
alone says is `adc` or `sbb` on the flags of `ucomis`.

  $ cg_test.py -o carry.s ${TESTDIR}/carry_fcmp.ll
  $ cat carry.s
  .text
  .globl\tadd_ole_f32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ole_f32,@function (esc)
  add_ole_f32:
  \tucomiss\t%xmm0, %xmm1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tadd_ole_f32, .Lfunc_end0-add_ole_f32 (esc)
  .text
  .globl\tadd_oge_f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_oge_f64,@function (esc)
  add_oge_f64:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tadd_oge_f64, .Lfunc_end1-add_oge_f64 (esc)
  .text
  .globl\tadd_ult_f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ult_f64,@function (esc)
  add_ult_f64:
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tadd_ult_f64, .Lfunc_end2-add_ult_f64 (esc)
  .text
  .globl\tadd_ugt_f32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ugt_f32,@function (esc)
  add_ugt_f32:
  \tucomiss\t%xmm0, %xmm1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tadd_ugt_f32, .Lfunc_end3-add_ugt_f32 (esc)
  .text
  .globl\tsub_ole_f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_ole_f64,@function (esc)
  sub_ole_f64:
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tadcq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tsub_ole_f64, .Lfunc_end4-sub_ole_f64 (esc)
  .text
  .globl\tadd_ole_one (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ole_one,@function (esc)
  add_ole_one:
  \tmovss\t.Lconst.add_ole_one.f32.3f800000(%rip), %xmm1 (esc)
  \tucomiss\t%xmm0, %xmm1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tadd_ole_one, .Lfunc_end5-add_ole_one (esc)
  .section\t.rodata (esc)
  .p2align\t2 (esc)
  .type\t.Lconst.add_ole_one.f32.3f800000,@object (esc)
  .Lconst.add_ole_one.f32.3f800000:
  \t.long\t1065353216 (esc)
  .size\t.Lconst.add_ole_one.f32.3f800000, 4 (esc)
  .text
  .globl\tadd_olt_f64 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_olt_f64,@function (esc)
  add_olt_f64:
  \txorl\t%eax, %eax (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tseta\t%al (esc)
  \taddq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tadd_olt_f64, .Lfunc_end6-add_olt_f64 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

carry_fcmp_check.ll runs them, NaNs among the inputs.

  $ cg_test.py -o check.s ${TESTDIR}/carry_fcmp_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o carry carry.s check.s && ./carry
  > fi
