  $ PATH=${TESTDIR}/../../..:$PATH

The counter arrives in RDX and leaves it before the loop, which reads RDX
as the implicit factor of its mulx on every iteration:

  $ cg_test.py ${TESTDIR}/regalloc_loop_fixed_read.ll
  .text
  .globl\tloop_fixed_read (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_fixed_read,@function (esc)
  loop_fixed_read:
  \txorl\t%eax, %eax (esc)
  \tmovabsq\t$14757395258967641293, %r8 (esc)
  \tmovq\t%rdx, %r9 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t(%rdi,%r9,8), %rdx (esc)
  \tmulxq\t%r8, %rdx, %rdx (esc)
  \tshrq\t$3, %rdx (esc)
  \taddq\t%rdx, %rax (esc)
  \tmovq\t%rdx, (%rsi,%r9,8) (esc)
  \tincq\t%r9 (esc)
  \tcmpq\t%r9, %rcx (esc)
  \tjne\t.LBB0_1 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_fixed_read, .Lfunc_end0-loop_fixed_read (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
