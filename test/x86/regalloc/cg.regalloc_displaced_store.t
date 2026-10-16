Keep: shrink wrapping, shared RSP joins and frame setup/teardown interact.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/regalloc_displaced_store.ll
  .text
  .globl\tfib (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfib,@function (esc)
  fib:
  \t.cfi_startproc (esc)
  \tcmpq\t$2, %rdi (esc)
  \tjb\t.LBB0_4 (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %rbx, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tleaq\t1(%rdi), %rbx (esc)
  \txorl\t%r15d, %r15d (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t-3(%rbx), %rdi (esc)
  \tcallq\tfib@PLT (esc)
  \taddq\t%rax, %r15 (esc)
  \tdecq\t%rbx (esc)
  \tcmpq\t$3, %rbx (esc)
  \tjae\t.LBB0_2 (esc)
  \tleaq\t1(%r15), %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_4:
  \t.cfi_restore %r15 (esc)
  \t.cfi_restore %rbx (esc)
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfib, .Lfunc_end0-fib (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
