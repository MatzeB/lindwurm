Instruction selection forms three-address LEAs directly for arithmetic
without a matching comparison, so the result can land in any register without
a forced copy: add_rr needs no mov, and a subtracted immediate
turns into a negative displacement. sub_flags_shared shows the exception: CSE
merges the subtraction with the compare, so ISel preserves the SUB after
checking the LLVM operand uses.

add_keeps_input computes ((a + b) >> 1) - a using a logical shift: the original
a stays live across the add, and the shift prevents arithmetic cancellation.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/lea.ll
  .text
  .globl\tadd_rr (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_rr,@function (esc)
  add_rr:
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tadd_rr, .Lfunc_end0-add_rr (esc)
  .text
  .globl\tadd_imm (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_imm,@function (esc)
  add_imm:
  \tleal\t7(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tadd_imm, .Lfunc_end1-add_imm (esc)
  .text
  .globl\tsub_imm (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_imm,@function (esc)
  sub_imm:
  \tleal\t-7(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tsub_imm, .Lfunc_end2-sub_imm (esc)
  .text
  .globl\tadd_self (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_self,@function (esc)
  add_self:
  \tleal\t(%rdi,%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tadd_self, .Lfunc_end3-add_self (esc)
  .text
  .globl\tadd_keeps_input (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_keeps_input,@function (esc)
  add_keeps_input:
  \tleal\t(%rdi,%rsi), %esi (esc)
  \tshrl\t$1, %esi (esc)
  \tmovq\t%rsi, %rax (esc)
  \tsubl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tadd_keeps_input, .Lfunc_end4-add_keeps_input (esc)
  .text
  .globl\tsub_flags_shared (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsub_flags_shared,@function (esc)
  sub_flags_shared:
  \tcmpl\t$7, %edi (esc)
  \tje\t.LBB5_2 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tretq (esc)
  .LBB5_2:
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tsub_flags_shared, .Lfunc_end5-sub_flags_shared (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
