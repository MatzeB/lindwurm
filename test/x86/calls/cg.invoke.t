Keep: landing-pad allocation, cleanup restoration and resume emission.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke.ll
  .text
  .globl\tcleanup (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcleanup,@function (esc)
  cleanup:
  .Lfunc_begin0:
  \t.cfi_startproc (esc)
  \t.cfi_personality 155, DW.ref.__gxx_personality_v0 (esc)
  \t.cfi_lsda 27, .Lexception0 (esc)
  \tsubq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rsi, %rdi (esc)
  .Leh0_1:
  \tcallq\tmay_throw@PLT (esc)
  .Leh0_2:
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rax, 8(%rsp) (esc)
  .Leh0_3:
  \tcallq\tmay_throw@PLT (esc)
  .Leh0_4:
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
  \t.uleb128 .LBB0_3-.Lfunc_begin0 (esc)
  \t.uleb128 0 (esc)
  \t.uleb128 .Leh0_3-.Lfunc_begin0 (esc)
  \t.uleb128 .Leh0_4-.Leh0_3 (esc)
  \t.uleb128 .LBB0_5-.Lfunc_begin0 (esc)
  \t.uleb128 0 (esc)
  \t.uleb128 .Leh0_4-.Lfunc_begin0 (esc)
  \t.uleb128 .Lfunc_end0-.Leh0_4 (esc)
  \t.byte\t0 (esc)
  \t.uleb128 0 (esc)
  .Lcst_end0:
  .text
  .globl\tshared_normal (esc)
  .p2align\t4, 0x90 (esc)
  .type\tshared_normal,@function (esc)
  shared_normal:
  .Lfunc_begin1:
  \t.cfi_startproc (esc)
  \t.cfi_personality 155, DW.ref.__gxx_personality_v0 (esc)
  \t.cfi_lsda 27, .Lexception1 (esc)
  \ttestb\t$1, %dil (esc)
  \tjne\t.LBB1_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB1_2:
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t%rsi, %rdi (esc)
  .Leh1_1:
  \tcallq\tmay_throw@PLT (esc)
  .Leh1_2:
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
  .section\t.gcc_except_table,"a",@progbits (esc)
  \t.p2align\t2, 0x0 (esc)
  GCC_except_table1:
  .Lexception1:
  \t.byte\t255 (esc)
  \t.byte\t255 (esc)
  \t.byte\t1 (esc)
  \t.uleb128 .Lcst_end1-.Lcst_begin1 (esc)
  .Lcst_begin1:
  \t.uleb128 .Leh1_1-.Lfunc_begin1 (esc)
  \t.uleb128 .Leh1_2-.Leh1_1 (esc)
  \t.uleb128 .LBB1_4-.Lfunc_begin1 (esc)
  \t.uleb128 0 (esc)
  \t.uleb128 .Leh1_2-.Lfunc_begin1 (esc)
  \t.uleb128 .Lfunc_end1-.Leh1_2 (esc)
  \t.byte\t0 (esc)
  \t.uleb128 0 (esc)
  .Lcst_end1:
  .hidden\tDW.ref.__gxx_personality_v0 (esc)
  .weak\tDW.ref.__gxx_personality_v0 (esc)
  .section\t.data.DW.ref.__gxx_personality_v0,"awG",@progbits,DW.ref.__gxx_personality_v0,comdat (esc)
  \t.p2align\t3, 0x0 (esc)
  .type\tDW.ref.__gxx_personality_v0,@object (esc)
  .size\tDW.ref.__gxx_personality_v0, 8 (esc)
  DW.ref.__gxx_personality_v0:
  \t.quad\t__gxx_personality_v0 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

The exception table's spelling on Mach-O (doc/x86_unwind.md): the
personality and the type infos through the GOT, no DW.ref and no stubs,
and the table in __TEXT,__gcc_except_tab.

  $ cg_test.py --object-format=macho ${TESTDIR}/exception_table.ll | grep -E 'cfi_personality|cfi_lsda|except|GOTPCREL|DW\.'
  \t.cfi_personality 155, ___gxx_personality_v0 (esc)
  \t.cfi_lsda 16, Lexception0 (esc)
  .section\t__TEXT,__gcc_except_tab (esc)
  GCC_except_table0:
  Lexception0:
  \t.long\t__ZTId@GOTPCREL+4 (esc)
  \t.long\t__ZTIi@GOTPCREL+4 (esc)
  \t.long\t__ZTIc@GOTPCREL+4 (esc)
