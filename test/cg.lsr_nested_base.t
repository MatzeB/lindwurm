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
  \tpushq\t%r14 (esc)
  \tpushq\t%r13 (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%edx, %edx (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB0_2 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tleaq\t8(%rbx), %rax (esc)
  \txorl\t%edx, %edx (esc)
  \tmovq\t%r12, %rbx (esc)
  \tmovq\t%r13, %r12 (esc)
  .LBB0_2:
  \tmovq\t%rax, %r9 (esc)
  \tmovq\t%rcx, %r8 (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB0_4 (esc)
  \t.p2align\t4 (esc)
  .LBB0_3:
  \tleaq\t8(%r10), %rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tmovq\t%rbx, %r9 (esc)
  \tmovq\t%r11, %r8 (esc)
  \tmovq\t%r12, %rbx (esc)
  \tmovq\t%r13, %r12 (esc)
  .LBB0_4:
  \tmovq\t%r9, %r11 (esc)
  \tmovq\t%r8, %r10 (esc)
  \tmovq\t%rax, %r9 (esc)
  \tmovq\t%rdx, %r8 (esc)
  \txorl\t%edx, %edx (esc)
  \tjmp\t.LBB0_6 (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \taddq\t$8, %rax (esc)
  \txorl\t%edx, %edx (esc)
  \tmovq\t%r9, %r8 (esc)
  \tmovq\t%r10, %r9 (esc)
  \tmovq\t%r11, %r10 (esc)
  \tmovq\t%rbx, %r11 (esc)
  \tmovq\t%r12, %rbx (esc)
  \tmovq\t%r13, %r12 (esc)
  .LBB0_6:
  \tmovq\t(%rdi,%rcx,8), %r14 (esc)
  \taddq\t%rax, %r14 (esc)
  \tmovq\t8(%rdi,%rcx,8), %r15 (esc)
  \taddq\t%rax, %r15 (esc)
  \tmovq\t%r12, %r13 (esc)
  \tmovq\t%rbx, %r12 (esc)
  \tmovq\t%r11, %rbx (esc)
  \tmovq\t%r10, %r11 (esc)
  \tmovq\t%r9, %r10 (esc)
  \tmovq\t%r8, %r9 (esc)
  .LBB0_7:
  \tmovsd\t(%r14,%rdx,8), %xmm0 (esc)
  \taddsd\t(%r15,%rdx,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%r14,%rdx,8) (esc)
  \tincq\t%rdx (esc)
  \tcmpq\t$4, %rdx (esc)
  \tjne\t.LBB0_7 (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_5 (esc)
  \tleaq\t1(%r9), %rdx (esc)
  \tcmpq\t%rsi, %rdx (esc)
  \tjne\t.LBB0_3 (esc)
  \tleaq\t1(%r11), %rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_1 (esc)
  \tmovq\t%r12, %rbx (esc)
  \tmovq\t%r13, %r12 (esc)
  \tpopq\t%r13 (esc)
  \tpopq\t%r14 (esc)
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
