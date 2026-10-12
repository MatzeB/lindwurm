  $ PATH=${TESTDIR}/../../..:$PATH

An extension read no further than its source's width leaves the register as
it is.

  $ cg_test.py -o demanded.s ${TESTDIR}/demanded_bits.ll
  $ cat demanded.s
  .text
  .globl\tcrc_index (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcrc_index,@function (esc)
  crc_index:
  \tmovq\t%rdi, %rax (esc)
  \txorq\t%rsi, %rax (esc)
  \tandq\t$255, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tcrc_index, .Lfunc_end0-crc_index (esc)
  .text
  .globl\ttruncated (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttruncated,@function (esc)
  truncated:
  \tmovq\t%rdi, %rax (esc)
  \timulq\t%rsi, %rax (esc)
  \tsubq\t%rsi, %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\ttruncated, .Lfunc_end1-truncated (esc)
  .text
  .globl\tnarrow_sum (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnarrow_sum,@function (esc)
  narrow_sum:
  \tmovq\t%rdi, %rax (esc)
  \taddl\t%esi, %eax (esc)
  \torq\t%rdx, %rax (esc)
  \tandq\t$255, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tnarrow_sum, .Lfunc_end2-narrow_sum (esc)
  .text
  .globl\tshifted (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshifted,@function (esc)
  shifted:
  \tmovq\t%rdi, %rax (esc)
  \tshlq\t$40, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tshifted, .Lfunc_end3-shifted (esc)
  .text
  .globl\tsign_masked (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsign_masked,@function (esc)
  sign_masked:
  \tleaq\t(%rdi,%rsi), %rax (esc)
  \tandq\t$65535, %rax (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tsign_masked, .Lfunc_end4-sign_masked (esc)
  .text
  .globl\twide_mask (esc)
  .p2align\t4, 0x90 (esc)
  .type\twide_mask,@function (esc)
  wide_mask:
  \tmovl\t%edi, %eax (esc)
  \txorq\t%rsi, %rax (esc)
  \tmovabsq\t$8589934591, %rcx (esc)
  \tandq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\twide_mask, .Lfunc_end5-wide_mask (esc)
  .text
  .globl\tshifted_right (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshifted_right,@function (esc)
  shifted_right:
  \tmovl\t%edi, %eax (esc)
  \txorq\t%rsi, %rax (esc)
  \tshrq\t$4, %rax (esc)
  \tandq\t$255, %rax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tshifted_right, .Lfunc_end6-shifted_right (esc)
  .text
  .globl\tshifted_too_little (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshifted_too_little,@function (esc)
  shifted_too_little:
  \tmovl\t%edi, %eax (esc)
  \tshlq\t$31, %rax (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tshifted_too_little, .Lfunc_end7-shifted_too_little (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

demanded_bits_check.ll runs them, with garbage above the narrow arguments.

  $ cg_test.py -o check.s ${TESTDIR}/demanded_bits_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o demanded demanded.s check.s && ./demanded
  > fi
