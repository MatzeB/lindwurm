Keep: emitted register spelling and nesting; pass guards are in .mi files.

One-slot stack adjustments as emitted (push_pop_adjust.mi has the rest):
the push of the ARBITRARY register names rax, and the slot's push and pop
nest inside those of the callee-saved registers.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - --function=int_return --function=after_saves ${TESTDIR}/push_pop_adjust.ll
  .text
  .globl\tint_return (esc)
  .p2align\t4, 0x90 (esc)
  .type\tint_return,@function (esc)
  int_return:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tcallq\th@PLT (esc)
  \tincl\t%eax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tint_return, .Lfunc_end1-int_return (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tafter_saves (esc)
  .p2align\t4, 0x90 (esc)
  .type\tafter_saves,@function (esc)
  after_saves:
  \t.cfi_startproc (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%r14 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %r14, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \txorl\t%r15d, %r15d (esc)
  \tmovq\t%rdi, %r14 (esc)
  \t.p2align\t4 (esc)
  .LBB5_1:
  \txorl\t%edi, %edi (esc)
  \tcallq\th@PLT (esc)
  \tmovl\t%eax, %eax (esc)
  \taddq\t%rax, %r15 (esc)
  \tcmpq\t%r14, %r15 (esc)
  \tjb\t.LBB5_1 (esc)
  \tmovq\t%r15, %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%r14 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %r14 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %r15 (esc)
  \tretq (esc)
  .Lfunc_end5:
  .size\tafter_saves, .Lfunc_end5-after_saves (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
