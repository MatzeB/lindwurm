Keep: LLVM-only strength reduction and final nested memory addresses.

The row pointers are loaded anew for each pair, then receive the recurring
byte offset. Each enclosing counter advances its own offset by 8; the
innermost loop adds four doubles without replacing the loaded row base.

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
  \t.cfi_startproc (esc)
  \tpushq\t%rbp (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbp, -16 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %rbx, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ebp, %ebp (esc)
  \tmovq\t%rsi, %rbx (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovq\t%rax, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  .LBB0_2:
  \tmovq\t%rcx, %r8 (esc)
  \txorl\t%esi, %esi (esc)
  .LBB0_3:
  \tmovq\t(%rdi,%rsi,8), %r9 (esc)
  \taddq\t%r8, %r9 (esc)
  \tmovq\t8(%rdi,%rsi,8), %r10 (esc)
  \taddq\t%r8, %r10 (esc)
  \txorl\t%r11d, %r11d (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tmovsd\t(%r9,%r11,8), %xmm0 (esc)
  \taddsd\t(%r10,%r11,8), %xmm0 (esc)
  \tmovsd\t%xmm0, (%r9,%r11,8) (esc)
  \tincq\t%r11 (esc)
  \tcmpq\t$4, %r11 (esc)
  \tjne\t.LBB0_4 (esc)
  \tincq\t%rsi (esc)
  \taddq\t$8, %r8 (esc)
  \tcmpq\t%rbx, %rsi (esc)
  \tjne\t.LBB0_3 (esc)
  \tincq\t%rdx (esc)
  \taddq\t$8, %rcx (esc)
  \tcmpq\t%rbx, %rdx (esc)
  \tjne\t.LBB0_2 (esc)
  \tincq\t%rbp (esc)
  \taddq\t$8, %rax (esc)
  \tcmpq\t%rbx, %rbp (esc)
  \tjne\t.LBB0_1 (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %rbx (esc)
  \tpopq\t%rbp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnest, .Lfunc_end0-nest (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
