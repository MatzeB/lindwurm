  $ PATH=${TESTDIR}/..:$PATH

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
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%r13 (esc)
  \tpushq\t%r12 (esc)
  \tpushq\t%rbx (esc)
  \tmovq\t$-1, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tcmpq\t$0, 8(%rcx,%rax,8) (esc)
  \tleaq\t1(%rax), %rax (esc)
  \tje\t.LBB0_1 (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tje\t.LBB0_8 (esc)
  \tmovl\t$128, %r9d (esc)
  \txorl\t%r10d, %r10d (esc)
  \tmovl\t$128, %r11d (esc)
  \tmovq\t%r10, %rbx (esc)
  \tmovq\t%rsi, %r15 (esc)
  \tmovq\t%rax, %r14 (esc)
  \tmovq\t%rcx, %rsi (esc)
  \tmovq\t%rax, %rcx (esc)
  \tmovq\t%rdx, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tshlq\t$1, %r10 (esc)
  \tleaq\t2(%r10), %r12 (esc)
  \torq\t$1, %r10 (esc)
  \tmovzbl\t(%rax), %r13d (esc)
  \ttestq\t%r13, %r9 (esc)
  \tcmoveq\t%r10, %r12 (esc)
  \tdecq\t%rcx (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \tmovq\t8(%rsi,%rcx,8), %r10 (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%r10, %r12 (esc)
  \tja\t.LBB0_5 (esc)
  \tcmpq\t%r10, %r12 (esc)
  \tje\t.LBB0_9 (esc)
  .LBB0_7:
  \tmovq\t%r9, %r10 (esc)
  \tshrq\t$1, %r10 (esc)
  \tcmpq\t$2, %r9 (esc)
  \tcmovbq\t%r11, %r10 (esc)
  \tadcq\t$0, %rax (esc)
  \tmovq\t%r10, %r9 (esc)
  \tmovq\t%r12, %r10 (esc)
  \tcmpq\t%r15, %rbx (esc)
  \tjb\t.LBB0_4 (esc)
  .LBB0_8:
  \tmovq\t%rdx, %rdi (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r13 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tjmp\tfree@PLT (esc)
  \t.p2align\t4 (esc)
  .LBB0_9:
  \tmovzbl\t(%r8,%rcx), %ecx (esc)
  \tmovb\t%cl, (%rdi) (esc)
  \tincq\t%rbx (esc)
  \tincq\t%rdi (esc)
  \tmovq\t%r14, %rcx (esc)
  \txorl\t%r12d, %r12d (esc)
  \tjmp\t.LBB0_7 (esc)
  .Lfunc_end0:
  .size\tdecode, .Lfunc_end0-decode (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
