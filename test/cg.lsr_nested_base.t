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
  \tsubq\t$8, %rsp (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rax, %r8 (esc)
  \tmovq\t%rcx, %rdx (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB0_3 (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t8(%r9), %rax (esc)
  \tmovq\t%rbx, %r8 (esc)
  \tmovq\t%r10, %rdx (esc)
  \tmovq\t%r15, %rbx (esc)
  .LBB0_3:
  \tmovq\t%r8, %r10 (esc)
  \tmovq\t%rdx, %r9 (esc)
  \tmovq\t%rax, %r8 (esc)
  \tmovq\t%rcx, %rdx (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB0_5 (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tleaq\t8(%rdx), %rax (esc)
  \tmovq\t%r8, %rdx (esc)
  \tmovq\t%r9, %r8 (esc)
  \tmovq\t%r10, %r9 (esc)
  \tmovq\t%rbx, %r10 (esc)
  \tmovq\t%r15, %rbx (esc)
  .LBB0_5:
  \tmovq\t(%rdi,%rcx,8), %r11 (esc)
  \taddq\t%rax, %r11 (esc)
  \tmovq\t8(%rdi,%rcx,8), %r14 (esc)
  \taddq\t%rax, %r14 (esc)
  \tmovq\t%rbx, %r15 (esc)
  \tmovq\t%r10, %rbx (esc)
  \tmovq\t%r9, %r10 (esc)
  \tmovq\t%r8, %r9 (esc)
  \tmovq\t%rdx, %r8 (esc)
  \tmovq\t%rax, %rdx (esc)
  \txorl\t%eax, %eax (esc)
  .LBB0_6:
  \tmovsd\t(%r11,%rax,8), %xmm0 (esc)
  \taddsd\t(%r14,%rax,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%r11,%rax,8) (esc)
  \tincq\t%rax (esc)
  \tcmpq\t$4, %rax (esc)
  \tjne\t.LBB0_6 (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_4 (esc)
  \tleaq\t1(%r8), %rcx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_2 (esc)
  \tleaq\t1(%r10), %rcx (esc)
  \tleaq\t8(%rbx), %rax (esc)
  \tmovq\t%r15, %rbx (esc)
  \tcmpq\t%rsi, %rcx (esc)
  \tjne\t.LBB0_1 (esc)
  \taddq\t$8, %rsp (esc)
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
