Memory ADD/SUB/AND flags feed the branch or SETcc directly. A signed
greater-than test after increment needs TEST to clear overflow. Across a
call or another flag definition, recompute the comparison from the preserved
value; do not reuse clobbered flags or repeat the memory side effect.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o flags.s ${TESTDIR}/read_modify_write_flags.ll
  $ cat flags.s
  .text
  .globl\tdecrement_is_zero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdecrement_is_zero,@function (esc)
  decrement_is_zero:
  \taddq\t$-1, (%rdi) (esc)
  \tje\t.LBB0_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB0_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tdecrement_is_zero, .Lfunc_end0-decrement_is_zero (esc)
  .text
  .globl\tsubtract_is_negative (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsubtract_is_negative,@function (esc)
  subtract_is_negative:
  \txorl\t%eax, %eax (esc)
  \tsubl\t%esi, (%rdi) (esc)
  \tsets\t%al (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tsubtract_is_negative, .Lfunc_end1-subtract_is_negative (esc)
  .text
  .globl\tmask_is_nonzero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmask_is_nonzero,@function (esc)
  mask_is_nonzero:
  \txorl\t%eax, %eax (esc)
  \tandl\t$12, (%rdi) (esc)
  \tsetbe\t%al (esc)
  \tleal\t7(%rax,%rax), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tmask_is_nonzero, .Lfunc_end2-mask_is_nonzero (esc)
  .text
  .globl\tincrement_is_positive (esc)
  .p2align\t4, 0x90 (esc)
  .type\tincrement_is_positive,@function (esc)
  increment_is_positive:
  \tmovl\t(%rdi), %eax (esc)
  \tincl\t%eax (esc)
  \tmovl\t%eax, (%rdi) (esc)
  \ttestl\t%eax, %eax (esc)
  \tsetg\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tincrement_is_positive, .Lfunc_end3-increment_is_positive (esc)
  .text
  .globl\tdecrement_then_call (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdecrement_then_call,@function (esc)
  decrement_then_call:
  \tpushq\t%rbx (esc)
  \tmovq\t(%rdi), %rbx (esc)
  \tmovq\t%rbx, %rax (esc)
  \tdecq\t%rax (esc)
  \tmovq\t%rax, (%rdi) (esc)
  \tcallq\tclobber@PLT (esc)
  \tdecq\t%rbx (esc)
  \tje\t.LBB4_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .LBB4_2:
  \tmovl\t$1, %eax (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tdecrement_then_call, .Lfunc_end4-decrement_then_call (esc)
  .text
  .globl\tcompared_later (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcompared_later,@function (esc)
  compared_later:
  \tmovq\t(%rdi), %rax (esc)
  \tdecq\t%rax (esc)
  \tmovq\t%rax, (%rdi) (esc)
  \ttestb\t$1, %sil (esc)
  \tjne\t.LBB5_2 (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .LBB5_2:
  \ttestq\t%rax, %rax (esc)
  \tsete\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tcompared_later, .Lfunc_end5-compared_later (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
