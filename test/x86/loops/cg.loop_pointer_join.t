Keep: address protection, two schedulers and allocation interact.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.cfi_startproc (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rdi, (%rsi) (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_4 (esc)
  .LBB0_2:
  \tmovzbl\t(%rdi), %eax (esc)
  \tincq\t%rdi (esc)
  \tcmpb\t$191, %al (esc)
  \tjbe\t.LBB0_1 (esc)
  \tmovq\t%rdi, (%rsi) (esc)
  \tmovzbl\t(%rdi), %ecx (esc)
  \taddq\t%rcx, %rdi (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_4:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

  $ cg_test.py --check-regalloc --scheduler current ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.cfi_startproc (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rdi, (%rsi) (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_4 (esc)
  .LBB0_2:
  \tmovzbl\t(%rdi), %eax (esc)
  \tincq\t%rdi (esc)
  \tcmpb\t$191, %al (esc)
  \tjbe\t.LBB0_1 (esc)
  \tmovq\t%rdi, (%rsi) (esc)
  \tmovzbl\t(%rdi), %ecx (esc)
  \taddq\t%rcx, %rdi (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_4:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

  $ cg_test.py --check-regalloc --no-x86-isel-am-protect ${TESTDIR}/loop_pointer_join.ll
  .text
  .globl\tloop_pointer_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_pointer_join,@function (esc)
  loop_pointer_join:
  \t.cfi_startproc (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovq\t%rcx, %rdi (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_4 (esc)
  .LBB0_2:
  \tmovzbl\t(%rdi), %eax (esc)
  \tleaq\t1(%rdi), %rcx (esc)
  \tcmpb\t$191, %al (esc)
  \tjbe\t.LBB0_1 (esc)
  \tmovq\t%rcx, (%rsi) (esc)
  \tmovzbl\t1(%rdi), %ecx (esc)
  \tleaq\t1(%rdi,%rcx), %rcx (esc)
  \tjmp\t.LBB0_1 (esc)
  .LBB0_4:
  \tmovq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_pointer_join, .Lfunc_end0-loop_pointer_join (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
