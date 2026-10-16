Strength reduction rewrites a landing pad's phi operand in front of the
invoke instead of splitting the unwind edge (doc/strength_reduction.md),
which left the landing block without its invokes (7zip).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/lsr_unwind_phi.ll
  .text
  .globl\tscan (esc)
  .p2align\t4, 0x90 (esc)
  .type\tscan,@function (esc)
  scan:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \txorl\t%edi, %edi (esc)
  \tcallq\tmake@PLT (esc)
  \tmovq\t%rax, %rcx (esc)
  \tmovq\t(%rsp), %rdx (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tmovl\t(%rcx), %esi (esc)
  \taddq\t$4, %rcx (esc)
  \ttestb\t$1, %dl (esc)
  \tje\t.LBB0_2 (esc)
  \txorl\t%edi, %edi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tcallq\tthrow@PLT (esc)
  \tud2 (esc)
  .LBB0_5:
  \txorl\t%eax, %eax (esc)
  \tmovl\t$0, (%rax) (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_6:
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovl\t$0, (%rax) (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tscan, .Lfunc_end0-scan (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
