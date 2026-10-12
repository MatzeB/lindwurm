  $ PATH=${TESTDIR}/../../..:$PATH

Adding or subtracting an unsigned comparison's outcome is `adc` or `sbb` on
its carry.

  $ cg_test.py -o carry.s ${TESTDIR}/carry_arithmetic.ll
  $ cat carry.s
  .text
  .globl\tadd_ult (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ult,@function (esc)
  add_ult:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tadd_ult, .Lfunc_end0-add_ult (esc)
  .text
  .globl\tadd_uge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_uge,@function (esc)
  add_uge:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tadd_uge, .Lfunc_end1-add_uge (esc)
  .text
  .globl\tadd_ugt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ugt,@function (esc)
  add_ugt:
  \tcmpq\t%rdi, %rsi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tadd_ugt, .Lfunc_end2-add_ugt (esc)
  .text
  .globl\tadd_ule (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ule,@function (esc)
  add_ule:
  \tcmpq\t%rdi, %rsi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tadd_ule, .Lfunc_end3-add_ule (esc)
  .text
  .globl\tadd_ugt_constant (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ugt_constant,@function (esc)
  add_ugt_constant:
  \tcmpq\t$8, %rdi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tadd_ugt_constant, .Lfunc_end4-add_ugt_constant (esc)
  .text
  .globl\tadd_ule_constant (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ule_constant,@function (esc)
  add_ule_constant:
  \tcmpq\t$8, %rdi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tadd_ule_constant, .Lfunc_end5-add_ule_constant (esc)
  .text
  .globl\tadd_ugt_wide_constant (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ugt_wide_constant,@function (esc)
  add_ugt_wide_constant:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t$2147483647, %rdi (esc)
  \tseta\t%al (esc)
  \taddq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tadd_ugt_wide_constant, .Lfunc_end6-add_ugt_wide_constant (esc)
  .text
  .globl\tadd_eq_zero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_eq_zero,@function (esc)
  add_eq_zero:
  \tcmpq\t$1, %rdi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tadd_eq_zero, .Lfunc_end7-add_eq_zero (esc)
  .text
  .globl\tadd_ne_zero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ne_zero,@function (esc)
  add_ne_zero:
  \tcmpq\t$1, %rdi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tsbbq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tadd_ne_zero, .Lfunc_end8-add_ne_zero (esc)
  .text
  .globl\tsub_ult (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_ult,@function (esc)
  sub_ult:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tsbbq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end9:
  .size\tsub_ult, .Lfunc_end9-sub_ult (esc)
  .text
  .globl\tsub_uge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_uge,@function (esc)
  sub_uge:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end10:
  .size\tsub_uge, .Lfunc_end10-sub_uge (esc)
  .text
  .globl\tadd_sext_ult (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_sext_ult,@function (esc)
  add_sext_ult:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tsbbq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end11:
  .size\tadd_sext_ult, .Lfunc_end11-add_sext_ult (esc)
  .text
  .globl\tsub_sext_ult (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_sext_ult,@function (esc)
  sub_sext_ult:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end12:
  .size\tsub_sext_ult, .Lfunc_end12-sub_sext_ult (esc)
  .text
  .globl\tadd_sext_uge (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_sext_uge,@function (esc)
  add_sext_uge:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcq\t$-1, %rax (esc)
  \tretq (esc)
  .Lfunc_end13:
  .size\tadd_sext_uge, .Lfunc_end13-add_sext_uge (esc)
  .text
  .globl\tadd_ult_32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ult_32,@function (esc)
  add_ult_32:
  \tcmpl\t%esi, %edi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end14:
  .size\tadd_ult_32, .Lfunc_end14-add_ult_32 (esc)
  .text
  .globl\tadd_ult_8 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ult_8,@function (esc)
  add_ult_8:
  \tcmpb\t%sil, %dil (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end15:
  .size\tadd_ult_8, .Lfunc_end15-add_ult_8 (esc)
  .text
  .globl\tadd_ult_16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_ult_16,@function (esc)
  add_ult_16:
  \tcmpq\t%rsi, %rdi (esc)
  \tmovq\t%rdx, %rax (esc)
  \tadcl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end16:
  .size\tadd_ult_16, .Lfunc_end16-add_ult_16 (esc)
  .text
  .globl\tadvance (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadvance,@function (esc)
  advance:
  \tcmpq\t$2, %rsi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end17:
  .size\tadvance, .Lfunc_end17-advance (esc)
  .text
  .globl\tshared_flags (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshared_flags,@function (esc)
  shared_flags:
  \tmovq\t%rdi, %rax (esc)
  \tshrq\t$1, %rax (esc)
  \tcmpq\t$2, %rdi (esc)
  \tmovl\t$128, %ecx (esc)
  \tcmovbq\t%rcx, %rax (esc)
  \tmovq\t%rax, (%rdx) (esc)
  \tmovq\t%rsi, %rax (esc)
  \tadcq\t$0, %rax (esc)
  \tretq (esc)
  .Lfunc_end18:
  .size\tshared_flags, .Lfunc_end18-shared_flags (esc)
  .text
  .globl\tadd_slt (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_slt,@function (esc)
  add_slt:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetl\t%al (esc)
  \taddq\t%rdx, %rax (esc)
  \tretq (esc)
  .Lfunc_end19:
  .size\tadd_slt, .Lfunc_end19-add_slt (esc)
  .text
  .globl\tadd_shared_zext (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_shared_zext,@function (esc)
  add_shared_zext:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetb\t%al (esc)
  \tmovq\t%rax, (%rcx) (esc)
  \taddq\t%rdx, %rax (esc)
  \tretq (esc)
  .Lfunc_end20:
  .size\tadd_shared_zext, .Lfunc_end20-add_shared_zext (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

carry_arithmetic_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/carry_arithmetic_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o carry carry.s check.s && ./carry
  > fi
