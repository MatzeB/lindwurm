  $ PATH=${TESTDIR}/..:$PATH

Strength reduction keeps the row pointer of an address whose offset recurs
in three enclosing loops.

  $ cg_test.py -o nest.s ${TESTDIR}/lsr_nested_base.ll
  $ cat nest.s
  .text
  .globl\tnest (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnest,@function (esc)
  nest:
  \tpushq\t%r15 (esc)
  \tpushq\t%rbx (esc)
  \tsubq\t$8, %rsp (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rax, %rdx (esc)
  \txorl\t%r8d, %r8d (esc)
  .LBB0_2:
  \tmovq\t%rdx, %r10 (esc)
  \txorl\t%r9d, %r9d (esc)
  .LBB0_3:
  \tmovq\t(%rdi,%r9,8), %r11 (esc)
  \taddq\t%r10, %r11 (esc)
  \tmovq\t8(%rdi,%r9,8), %rbx (esc)
  \taddq\t%r10, %rbx (esc)
  \tmovq\t%rbx, %r15 (esc)
  \tmovq\t%r11, %rbx (esc)
  \txorl\t%r11d, %r11d (esc)
  .LBB0_4:
  \tmovsd\t(%rbx,%r11,8), %xmm0 (esc)
  \taddsd\t(%r15,%r11,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%rbx,%r11,8) (esc)
  \tincq\t%r11 (esc)
  \tcmpq\t$4, %r11 (esc)
  \tjne\t.LBB0_4 (esc)
  \tincq\t%r9 (esc)
  \taddq\t$8, %r10 (esc)
  \tcmpq\t%rsi, %r9 (esc)
  \tjne\t.LBB0_3 (esc)
  \tincq\t%r8 (esc)
  \taddq\t$8, %rdx (esc)
  \tcmpq\t%rsi, %r8 (esc)
  \tjne\t.LBB0_2 (esc)
  \tincq\t%rcx (esc)
  \taddq\t$8, %rax (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_1 (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnest, .Lfunc_end0-nest (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

lsr_nested_base_check.ll runs it.

  $ cg_test.py -o check.s ${TESTDIR}/lsr_nested_base_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o nest nest.s check.s && ./nest
  > fi
