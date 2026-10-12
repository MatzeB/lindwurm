  $ PATH=${TESTDIR}/../../..:$PATH

Booleans only read as bytes skip the movzx after setcc, combine on bytes,
and a branch or select reuses the combination's flags.

  $ cg_test.py -o bool.s ${TESTDIR}/byte_booleans.ll
  $ cat bool.s
  .text
  .globl\tall_set (esc)
  .p2align\t4, 0x90 (esc)
  .type\tall_set,@function (esc)
  all_set:
  \ttestq\t%rdi, %rdi (esc)
  \tsetne\t%al (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tsetne\t%sil (esc)
  \tandb\t%sil, %al (esc)
  \ttestq\t%rdx, %rdx (esc)
  \tsetne\t%dl (esc)
  \tandb\t%dl, %al (esc)
  \ttestq\t%rcx, %rcx (esc)
  \tsetne\t%cl (esc)
  \tandb\t%cl, %al (esc)
  \tjne\t.LBB0_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB0_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tall_set, .Lfunc_end0-all_set (esc)
  .text
  .globl\teither_negative (esc)
  .p2align\t4, 0x90 (esc)
  .type\teither_negative,@function (esc)
  either_negative:
  \ttestq\t%rdi, %rdi (esc)
  \tsets\t%al (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tsets\t%sil (esc)
  \torb\t%sil, %al (esc)
  \tjne\t.LBB1_2 (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .LBB1_2:
  \tmovq\t%rdx, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\teither_negative, .Lfunc_end1-either_negative (esc)
  .text
  .globl\texactly_one_zero (esc)
  .p2align\t4, 0x90 (esc)
  .type\texactly_one_zero,@function (esc)
  exactly_one_zero:
  \ttestq\t%rdi, %rdi (esc)
  \tsete\t%al (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tsete\t%sil (esc)
  \txorb\t%sil, %al (esc)
  \tmovq\t%rcx, %rax (esc)
  \tcmovneq\t%rdx, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\texactly_one_zero, .Lfunc_end2-exactly_one_zero (esc)
  .text
  .globl\tdiffer_not (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdiffer_not,@function (esc)
  differ_not:
  \tcmpl\t%edx, %edi (esc)
  \tseta\t%al (esc)
  \tcmpl\t%edx, %esi (esc)
  \tseta\t%cl (esc)
  \txorb\t%cl, %al (esc)
  \txorb\t$1, %al (esc)
  \tjne\t.LBB3_2 (esc)
  \tmovl\t$9, %eax (esc)
  \tretq (esc)
  .LBB3_2:
  \tmovl\t$7, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tdiffer_not, .Lfunc_end3-differ_not (esc)
  .text
  .globl\tordered_and_positive (esc)
  .p2align\t4, 0x90 (esc)
  .type\tordered_and_positive,@function (esc)
  ordered_and_positive:
  \txorps\t%xmm1, %xmm1 (esc)
  \tucomisd\t%xmm1, %xmm0 (esc)
  \tseta\t%al (esc)
  \ttestl\t%edi, %edi (esc)
  \tsetg\t%cl (esc)
  \tandb\t%cl, %al (esc)
  \tjne\t.LBB4_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB4_2:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tordered_and_positive, .Lfunc_end4-ordered_and_positive (esc)
  .text
  .globl\treturned (esc)
  .p2align\t4, 0x90 (esc)
  .type\treturned,@function (esc)
  returned:
  \txorl\t%eax, %eax (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tsetne\t%al (esc)
  \txorl\t%ecx, %ecx (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tsetne\t%cl (esc)
  \tandl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\treturned, .Lfunc_end5-returned (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

byte_booleans_check.ll runs them.

  $ cg_test.py -o check.s ${TESTDIR}/byte_booleans_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o bool bool.s check.s && ./bool
  > fi
