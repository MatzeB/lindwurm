  $ PATH=${TESTDIR}/..:$PATH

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
  \tsubl\t%esi, (%rdi) (esc)
  \tsets\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tsubtract_is_negative, .Lfunc_end1-subtract_is_negative (esc)
  .text
  .globl\tmask_is_nonzero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmask_is_nonzero,@function (esc)
  mask_is_nonzero:
  \tandl\t$12, (%rdi) (esc)
  \tmovl\t$9, %eax (esc)
  \tmovl\t$7, %ecx (esc)
  \tcmoval\t%ecx, %eax (esc)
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
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovq\t(%rdi), %rbx (esc)
  \tmovq\t%rbx, %rax (esc)
  \tdecq\t%rax (esc)
  \tmovq\t%rax, (%rdi) (esc)
  \tcallq\tclobber@PLT (esc)
  \tdecq\t%rbx (esc)
  \tje\t.LBB4_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB4_2:
  \tmovl\t$1, %eax (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \taddq\t$8, %rsp (esc)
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
  \ttestb\t%sil, %sil (esc)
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

read_modify_write_flags_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/read_modify_write_flags_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o flags flags.s check.s && ./flags
  > fi
