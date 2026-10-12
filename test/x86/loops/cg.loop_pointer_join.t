  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovzbl\t(%rdi), %eax (esc)
  \tincq\t%rdi (esc)
  \tcmpb\t$191, %al (esc)
  \tjbe\t.LBB0_3 (esc)
  \tmovq\t%rdi, (%rsi) (esc)
  \tmovzbl\t(%rdi), %ecx (esc)
  \taddq\t%rcx, %rdi (esc)
  .LBB0_3:
  \ttestb\t%al, %al (esc)
  \tmovq\t%rdi, (%rsi) (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

  $ cg_test.py --check-regalloc --scheduler current ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovzbl\t(%rdi), %eax (esc)
  \tincq\t%rdi (esc)
  \tcmpb\t$191, %al (esc)
  \tjbe\t.LBB0_3 (esc)
  \tmovq\t%rdi, (%rsi) (esc)
  \tmovzbl\t(%rdi), %ecx (esc)
  \taddq\t%rcx, %rdi (esc)
  .LBB0_3:
  \tmovq\t%rdi, (%rsi) (esc)
  \ttestb\t%al, %al (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

  $ cg_test.py --check-regalloc --no-x86-isel-am-protect ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovzbl\t(%rdi), %eax (esc)
  \tcmpb\t$191, %al (esc)
  \tleaq\t1(%rdi), %rcx (esc)
  \tjbe\t.LBB0_3 (esc)
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovzbl\t1(%rdi), %ecx (esc)
  \tleaq\t1(%rdi,%rcx), %rcx (esc)
  .LBB0_3:
  \ttestb\t%al, %al (esc)
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovq\t%rcx, %rdi (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
