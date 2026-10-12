  $ PATH=${TESTDIR}/../../..:$PATH

The count stays in RCX and is added to in place; it is stored once before
the call that clobbers RCX, after the loop:

  $ cg_test.py ${TESTDIR}/regalloc_loop_count_call.ll
  .text
  .globl\tloop_count_call (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_count_call,@function (esc)
  loop_count_call:
  \tsubq\t$8, %rsp (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \txorl\t%edx, %edx (esc)
  \tcmpq\t$100, (%rdi,%rcx,8) (esc)
  \tsetl\t%dl (esc)
  \taddq\t%rdx, %rax (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%rcx, %rsi (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tcallq\treport@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_count_call, .Lfunc_end0-loop_count_call (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
