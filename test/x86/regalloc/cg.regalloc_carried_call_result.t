Keep: final allocation and edge-hoisting interaction for Ack entry/rare edges.

The zero-second-argument edge supplies 1; the recursive edge supplies the
call result in EAX. Both decrement the preserved first argument and feed
that value into the next iteration, with one final increment at the exit.

  $ PATH=${TESTDIR}/../../..:$PATH

The loop carries the call's result in RAX: nothing copies it on the back
edge, and the rare edge's constant stays out of the loop header.

  $ cg_test.py -o ack.s ${TESTDIR}/regalloc_carried_call_result.ll
  $ cat ack.s
  .text
  .globl\tAck (esc)
  .p2align\t4, 0x90 (esc)
  .type\tAck,@function (esc)
  Ack:
  \t.cfi_startproc (esc)
  \ttestl\t%edi, %edi (esc)
  \tje\t.LBB0_7 (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tmovq\t%rsi, %rax (esc)
  \tmovq\t%rdi, %r15 (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \ttestl\t%eax, %eax (esc)
  \tjne\t.LBB0_4 (esc)
  \tmovl\t$1, %eax (esc)
  \tjmp\t.LBB0_5 (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tleal\t-1(%rax), %esi (esc)
  \tmovq\t%r15, %rdi (esc)
  \tcallq\tAck@PLT (esc)
  .LBB0_5:
  \tdecl\t%r15d (esc)
  \tjne\t.LBB0_2 (esc)
  \tincl\t%eax (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %r15 (esc)
  \tretq (esc)
  .LBB0_7:
  \tleal\t1(%rsi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tAck, .Lfunc_end0-Ack (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
