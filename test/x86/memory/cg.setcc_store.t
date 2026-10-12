  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc -o - ${TESTDIR}/setcc_store.ll
  .text
  .globl\ttoggle (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttoggle,@function (esc)
  toggle:
  \tcmpb\t$0, (%rdi) (esc)
  \tsete\t(%rdi) (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\ttoggle, .Lfunc_end0-toggle (esc)
  .text
  .globl\ttwo_stores (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttwo_stores,@function (esc)
  two_stores:
  \ttestl\t%edi, %edi (esc)
  \tsets\t%al (esc)
  \tmovb\t%al, (%rsi) (esc)
  \tmovb\t%al, (%rdx) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\ttwo_stores, .Lfunc_end1-two_stores (esc)
  .text
  .globl\twide_use (esc)
  .p2align\t4, 0x90 (esc)
  .type\twide_use,@function (esc)
  wide_use:
  \ttestl\t%edi, %edi (esc)
  \tsete\t%al (esc)
  \tmovb\t%al, (%rsi) (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\twide_use, .Lfunc_end2-wide_use (esc)
  .text
  .globl\tindexed (esc)
  .p2align\t4, 0x90 (esc)
  .type\tindexed,@function (esc)
  indexed:
  \ttestl\t%edi, %edi (esc)
  \tsetg\t3(%rsi,%rdx,4) (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tindexed, .Lfunc_end3-indexed (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
