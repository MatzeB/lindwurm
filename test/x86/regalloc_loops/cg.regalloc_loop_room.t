  $ PATH=${TESTDIR}/../../..:$PATH

The constant 128 is set up in front of the loop, not inside it, from the
outer loop's header to its back edge:

  $ cg_test.py -o room.s ${TESTDIR}/regalloc_loop_room.ll
  $ sed -n '/^.LBB0_4:/,/jb.*LBB0_4/p' room.s | grep -c 'movl.\$128'
  0
  [1]
  $ cat room.s
  .text
  .globl\tdecode (esc)
  .p2align\t4, 0x90 (esc)
  .type\tdecode,@function (esc)
  decode:
  \tsubq\t$40, %rsp (esc)
  \tmovq\t$-1, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tcmpq\t$0, 8(%rcx,%rax,8) (esc)
  \tleaq\t1(%rax), %rax (esc)
  \tje\t.LBB0_1 (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tje\t.LBB0_12 (esc)
  \tmovq\t%r14, (%rsp) (esc)
  \tmovl\t$128, %r9d (esc)
  \txorl\t%r10d, %r10d (esc)
  \tmovl\t$128, %r11d (esc)
  \tmovq\t%rbx, 8(%rsp) (esc)
  \tmovq\t%r10, 16(%rsp) (esc)
  \tmovq\t%rsi, 24(%rsp) (esc)
  \tmovq\t%rax, 32(%rsp) (esc)
  \tmovq\t%rdx, %rsi (esc)
  \tjmp\t.LBB0_5 (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tmovq\t%rax, 16(%rsp) (esc)
  \tmovq\t%rdi, %rax (esc)
  \tmovq\t%r14, %r9 (esc)
  \tmovq\t%r10, %rdi (esc)
  \tmovq\t%rbx, %r10 (esc)
  .LBB0_5:
  \taddq\t%r10, %r10 (esc)
  \tmovzbl\t(%rsi), %ebx (esc)
  \ttestq\t%rbx, %r9 (esc)
  \tleaq\t2(%r10), %rbx (esc)
  \tleaq\t1(%r10), %r10 (esc)
  \tcmoveq\t%r10, %rbx (esc)
  \tdecq\t%rax (esc)
  .LBB0_6:
  \tmovq\t8(%rcx,%rax,8), %r10 (esc)
  \tincq\t%rax (esc)
  \tcmpq\t%rbx, %r10 (esc)
  \tjb\t.LBB0_6 (esc)
  \tcmpq\t%rbx, %r10 (esc)
  \tjne\t.LBB0_9 (esc)
  \tmovzbl\t(%r8,%rax), %eax (esc)
  \tmovb\t%al, (%rdi) (esc)
  \tmovq\t16(%rsp), %rax (esc)
  \tincq\t%rax (esc)
  \tincq\t%rdi (esc)
  \tmovq\t%rdi, %r10 (esc)
  \txorl\t%ebx, %ebx (esc)
  \tmovq\t32(%rsp), %rdi (esc)
  \tjmp\t.LBB0_10 (esc)
  \t.p2align\t4 (esc)
  .LBB0_9:
  \tmovq\t%rdi, %r10 (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t16(%rsp), %rax (esc)
  .LBB0_10:
  \tmovq\t%r9, %r14 (esc)
  \tshrq\t$1, %r14 (esc)
  \tcmpq\t$2, %r9 (esc)
  \tcmovbq\t%r11, %r14 (esc)
  \tadcq\t$0, %rsi (esc)
  \tcmpq\t24(%rsp), %rax (esc)
  \tjb\t.LBB0_4 (esc)
  \tmovq\t8(%rsp), %rbx (esc)
  \tmovq\t(%rsp), %r14 (esc)
  .LBB0_12:
  \tmovq\t%rdx, %rdi (esc)
  \taddq\t$40, %rsp (esc)
  \tjmp\tfree@PLT (esc)
  .Lfunc_end0:
  .size\tdecode, .Lfunc_end0-decode (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
