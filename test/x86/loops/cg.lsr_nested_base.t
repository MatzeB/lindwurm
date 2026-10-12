  $ PATH=${TESTDIR}/../../..:$PATH

Strength reduction keeps the row pointer of an address whose offset recurs
in three enclosing loops.

  $ cg_test.py -o nest.s ${TESTDIR}/lsr_nested_base.ll
  $ cat nest.s
  .text
  .globl\tnest (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnest,@function (esc)
  nest:
  \tsubq\t$24, %rsp (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tmovq\t%rax, 8(%rsp) (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \taddq\t$8, %rax (esc)
  \tmovq\t%rcx, 8(%rsp) (esc)
  .LBB0_2:
  \tmovq\t%rax, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  .LBB0_3:
  \tmovq\t%rcx, %r8 (esc)
  \txorl\t%esi, %esi (esc)
  .LBB0_4:
  \tmovq\t(%rdi,%rsi,8), %r9 (esc)
  \taddq\t%r8, %r9 (esc)
  \tmovq\t8(%rdi,%rsi,8), %r10 (esc)
  \taddq\t%r8, %r10 (esc)
  \txorl\t%r11d, %r11d (esc)
  .LBB0_5:
  \tmovsd\t(%r9,%r11,8), %xmm0 (esc)
  \taddsd\t(%r10,%r11,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%r9,%r11,8) (esc)
  \tincq\t%r11 (esc)
  \tcmpq\t$4, %r11 (esc)
  \tjne\t.LBB0_5 (esc)
  \tincq\t%rsi (esc)
  \taddq\t$8, %r8 (esc)
  \tcmpq\t(%rsp), %rsi (esc)
  \tjne\t.LBB0_4 (esc)
  \tincq\t%rdx (esc)
  \taddq\t$8, %rcx (esc)
  \tcmpq\t(%rsp), %rdx (esc)
  \tjne\t.LBB0_3 (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t(%rsp), %rcx (esc)
  \tjne\t.LBB0_1 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnest, .Lfunc_end0-nest (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

lsr_nested_base_check.ll runs it.

  $ cg_test.py -o check.s ${TESTDIR}/lsr_nested_base_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o nest nest.s check.s && ./nest
  > fi
