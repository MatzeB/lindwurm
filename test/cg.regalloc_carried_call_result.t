  $ PATH=${TESTDIR}/..:$PATH

The loop carries the call's result in RAX: nothing copies it on the back
edge, and the rare edge's constant stays out of the loop header.

  $ cg_test.py -o ack.s ${TESTDIR}/regalloc_carried_call_result.ll
  $ cat ack.s
  .text
  .globl\tAck (esc)
  .p2align\t4, 0x90 (esc)
  .type\tAck,@function (esc)
  Ack:
  \tmovq\t%rsi, %rax (esc)
  \ttestl\t%edi, %edi (esc)
  \tje\t.LBB0_7 (esc)
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rbx, %rcx (esc)
  \tmovq\t%rdi, %rbx (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \ttestl\t%eax, %eax (esc)
  \tjne\t.LBB0_4 (esc)
  \tmovl\t$1, %eax (esc)
  \tjmp\t.LBB0_5 (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tleal\t-1(%rax), %esi (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tmovq\t%rcx, %r15 (esc)
  \tcallq\tAck@PLT (esc)
  \tmovq\t%r15, %rcx (esc)
  .LBB0_5:
  \tdecl\t%ebx (esc)
  \tjne\t.LBB0_2 (esc)
  \tmovq\t%rcx, %rbx (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  .LBB0_7:
  \tincl\t%eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tAck, .Lfunc_end0-Ack (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

regalloc_carried_call_result_check.ll runs it.

  $ cg_test.py -o check.s ${TESTDIR}/regalloc_carried_call_result_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o ack ack.s check.s && ./ack
  > fi
