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
  \tsubq\t$40, %rsp (esc)
  \tmovq\t$-1, %rax (esc)
  \txchgq\t%rdx, %rdi (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tcmpq\t$0, 8(%rcx,%rax,8) (esc)
  \tleaq\t1(%rax), %rax (esc)
  \tje\t.LBB0_1 (esc)
  \ttestq\t%rsi, %rsi (esc)
  \tje\t.LBB0_10 (esc)
  \tmovl\t$128, %r9d (esc)
  \txorl\t%r10d, %r10d (esc)
  \tmovl\t$128, %r11d (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovq\t%r15, 8(%rsp) (esc)
  \tmovq\t%r14, 16(%rsp) (esc)
  \tmovq\t%r13, 24(%rsp) (esc)
  \tmovq\t%r12, 32(%rsp) (esc)
  \tmovq\t%rdi, %r15 (esc)
  \tmovq\t%rsi, %rbx (esc)
  \tmovq\t%rax, %r14 (esc)
  \txorl\t%esi, %esi (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \taddq\t%r10, %r10 (esc)
  \tmovzbl\t(%rdi), %r13d (esc)
  \ttestq\t%r13, %r9 (esc)
  \tleaq\t2(%r10), %r13 (esc)
  \tleaq\t1(%r10), %r10 (esc)
  \tcmoveq\t%r10, %r13 (esc)
  \tdecq\t%rax (esc)
  .LBB0_5:
  \tmovq\t8(%rcx,%rax,8), %r12 (esc)
  \tincq\t%rax (esc)
  \tcmpq\t%r12, %r13 (esc)
  \tja\t.LBB0_5 (esc)
  \tcmpq\t%r12, %r13 (esc)
  \tjne\t.LBB0_8 (esc)
  \tmovzbl\t(%r8,%rax), %eax (esc)
  \tmovb\t%al, (%rdx) (esc)
  \tincq\t%rsi (esc)
  \tincq\t%rdx (esc)
  \txorl\t%r13d, %r13d (esc)
  \tmovq\t%r14, %rax (esc)
  .LBB0_8:
  \tmovq\t%r9, %r12 (esc)
  \tshrq\t$1, %r12 (esc)
  \tcmpq\t$2, %r9 (esc)
  \tcmovbq\t%r11, %r12 (esc)
  \tadcq\t$0, %rdi (esc)
  \tmovq\t%r12, %r9 (esc)
  \tmovq\t%r13, %r10 (esc)
  \tcmpq\t%rbx, %rsi (esc)
  \tjb\t.LBB0_4 (esc)
  \tmovq\t%r15, %rdi (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \tmovq\t32(%rsp), %r12 (esc)
  \tmovq\t24(%rsp), %r13 (esc)
  \tmovq\t16(%rsp), %r14 (esc)
  \tmovq\t8(%rsp), %r15 (esc)
  .LBB0_10:
  \taddq\t$40, %rsp (esc)
  \tjmp\tfree@PLT (esc)
  .Lfunc_end0:
  .size\tdecode, .Lfunc_end0-decode (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
