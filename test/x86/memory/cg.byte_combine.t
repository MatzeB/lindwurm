  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/byte_combine.ll
  .text
  .globl\tread_be32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tread_be32,@function (esc)
  read_be32:
  \tmovbel\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tread_be32, .Lfunc_end0-read_be32 (esc)
  .text
  .globl\twrite_be32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\twrite_be32,@function (esc)
  write_be32:
  \tmovbel\t%esi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\twrite_be32, .Lfunc_end1-write_be32 (esc)
  .text
  .globl\twrite_be16 (esc)
  .p2align\t4, 0x90 (esc)
  .type\twrite_be16,@function (esc)
  write_be16:
  \tmovbew\t%si, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\twrite_be16, .Lfunc_end2-write_be16 (esc)
  .text
  .globl\tread_le32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\tread_le32,@function (esc)
  read_le32:
  \tmovl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tread_le32, .Lfunc_end3-read_le32 (esc)
  .text
  .globl\twrite_le32 (esc)
  .p2align\t4, 0x90 (esc)
  .type\twrite_le32,@function (esc)
  write_le32:
  \tmovl\t%esi, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\twrite_le32, .Lfunc_end4-write_le32 (esc)
  .text
  .globl\tread_be64_fallback (esc)
  .p2align\t4, 0x90 (esc)
  .type\tread_be64_fallback,@function (esc)
  read_be64_fallback:
  \tmovq\t(%rdi), %rax (esc)
  \tbswapq\t%rax (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tread_be64_fallback, .Lfunc_end5-read_be64_fallback (esc)
  .text
  .globl\tread_le32_mixed (esc)
  .p2align\t4, 0x90 (esc)
  .type\tread_le32_mixed,@function (esc)
  read_le32_mixed:
  \tmovl\t(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tread_le32_mixed, .Lfunc_end6-read_le32_mixed (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
