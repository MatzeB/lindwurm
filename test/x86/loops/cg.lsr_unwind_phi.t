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
  .Lfunc_begin0:
  \t.cfi_startproc (esc)
  \t.cfi_personality 155, DW.ref.__gxx_personality_v0 (esc)
  \t.cfi_lsda 27, .Lexception0 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \txorl\t%edi, %edi (esc)
  .Leh0_1:
  \tcallq\tmake@PLT (esc)
  .Leh0_2:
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
  .Leh0_3:
  \tcallq\tthrow@PLT (esc)
  .Leh0_4:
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
  .section\t.gcc_except_table,"a",@progbits (esc)
  \t.p2align\t2, 0x0 (esc)
  GCC_except_table0:
  .Lexception0:
  \t.byte\t255 (esc)
  \t.byte\t255 (esc)
  \t.byte\t1 (esc)
  \t.uleb128 .Lcst_end0-.Lcst_begin0 (esc)
  .Lcst_begin0:
  \t.uleb128 .Leh0_1-.Lfunc_begin0 (esc)
  \t.uleb128 .Leh0_2-.Leh0_1 (esc)
  \t.uleb128 .LBB0_5-.Lfunc_begin0 (esc)
  \t.uleb128 0 (esc)
  \t.uleb128 .Leh0_3-.Lfunc_begin0 (esc)
  \t.uleb128 .Leh0_4-.Leh0_3 (esc)
  \t.uleb128 .LBB0_6-.Lfunc_begin0 (esc)
  \t.uleb128 0 (esc)
  .Lcst_end0:
  .hidden\tDW.ref.__gxx_personality_v0 (esc)
  .weak\tDW.ref.__gxx_personality_v0 (esc)
  .section\t.data.DW.ref.__gxx_personality_v0,"awG",@progbits,DW.ref.__gxx_personality_v0,comdat (esc)
  \t.p2align\t3, 0x0 (esc)
  .type\tDW.ref.__gxx_personality_v0,@object (esc)
  .size\tDW.ref.__gxx_personality_v0, 8 (esc)
  DW.ref.__gxx_personality_v0:
  \t.quad\t__gxx_personality_v0 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
