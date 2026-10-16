Keep: landing-pad allocation, cleanup restoration and resume emission.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke.ll
  .text
  .globl\tcleanup (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcleanup,@function (esc)
  cleanup:
  \t.cfi_startproc (esc)
  \tsubq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rax, 8(%rsp) (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \taddl\t%ecx, %eax (esc)
  \taddq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_3:
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovl\t$1, %ecx (esc)
  .LBB0_4:
  \tmovq\t(%rsp), %rdi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tmovq\t%rcx, 8(%rsp) (esc)
  \tcallq\tdestroy@PLT (esc)
  \tmovq\t8(%rsp), %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tmovq\t(%rsp), %rdi (esc)
  \tcallq\t_Unwind_Resume@PLT (esc)
  \tud2 (esc)
  .LBB0_5:
  \tmovl\t$2, %ecx (esc)
  \tjmp\t.LBB0_4 (esc)
  .Lfunc_end0:
  .size\tcleanup, .Lfunc_end0-cleanup (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tshared_normal (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshared_normal,@function (esc)
  shared_normal:
  \t.cfi_startproc (esc)
  \ttestb\t$1, %dil (esc)
  \tjne\t.LBB1_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB1_2:
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rsi, %rdi (esc)
  \tcallq\tmay_throw@PLT (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB1_4:
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcallq\t_Unwind_Resume@PLT (esc)
  \tud2 (esc)
  .Lfunc_end1:
  .size\tshared_normal, .Lfunc_end1-shared_normal (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
