  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/store_merging.ll
  .text
  .globl\tpair (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpair,@function (esc)
  pair:
  \tmovabsq\t$34359738375, %rax (esc)
  \tmovq\t%rax, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tpair, .Lfunc_end0-pair (esc)
  .text
  .globl\tpair_reversed (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpair_reversed,@function (esc)
  pair_reversed:
  \tmovabsq\t$34359738375, %rax (esc)
  \tmovq\tg@GOTPCREL(%rip), %rcx (esc)
  \tmovq\t%rax, 32(%rcx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tpair_reversed, .Lfunc_end1-pair_reversed (esc)
  .text
  .globl\tfour_halves (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfour_halves,@function (esc)
  four_halves:
  \tmovabsq\t$1125912791875585, %rax (esc)
  \tmovq\t%rax, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tfour_halves, .Lfunc_end2-four_halves (esc)
  .text
  .globl\tbytes_all_ones (esc)
  .p2align\t4, 0x90 (esc)
  .type\tbytes_all_ones,@function (esc)
  bytes_all_ones:
  \tmovw\t$65535, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tbytes_all_ones, .Lfunc_end3-bytes_all_ones (esc)
  .text
  .globl\tload_between (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_between,@function (esc)
  load_between:
  \tmovl\t$7, (%rdi) (esc)
  \tmovl\t(%rdi), %eax (esc)
  \tmovl\t$8, 4(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tload_between, .Lfunc_end4-load_between (esc)
  .text
  .globl\tdifferent_bases (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdifferent_bases,@function (esc)
  different_bases:
  \tmovl\t$7, (%rdi) (esc)
  \tmovl\t$8, 4(%rsi) (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tdifferent_bases, .Lfunc_end5-different_bases (esc)
  .text
  .globl\tgap (esc)
  .p2align\t4, 0x90 (esc)
  .type\tgap,@function (esc)
  gap:
  \tmovl\t$7, (%rdi) (esc)
  \tmovl\t$8, 8(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tgap, .Lfunc_end6-gap (esc)
  .text
  .globl\tvolatile_second (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvolatile_second,@function (esc)
  volatile_second:
  \tmovl\t$7, (%rdi) (esc)
  \tmovl\t$8, 4(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end7:
  .size\tvolatile_second, .Lfunc_end7-volatile_second (esc)
  .text
  .globl\tdifferent_sizes (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdifferent_sizes,@function (esc)
  different_sizes:
  \tmovl\t$7, (%rdi) (esc)
  \tmovw\t$8, 4(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end8:
  .size\tdifferent_sizes, .Lfunc_end8-different_sizes (esc)
  .bss
  .p2align\t2 (esc)
  .globl\tg (esc)
  .type\tg,@object (esc)
  g:
  \t.zero\t64 (esc)
  .size\tg, 64 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
