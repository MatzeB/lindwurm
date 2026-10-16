`llvm.modf` calls libm's `modf`, or `modff` for a float, which returns the
fractional part and stores the integral one through its pointer argument:
a slot of the frame, read back after the call (x86/isel/lower_generic.py),
as llc does. The pair is rebuilt with insertvalue, whose extractvalues
simplification folds.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o modf.s ${TESTDIR}/modf.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' modf.s
  fraction_plus_twice_integral:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tmodf@PLT (esc)
  \tmovsd\t(%rsp), %xmm1 (esc)
  \tmovaps\t%xmm1, %xmm2 (esc)
  \taddsd\t%xmm1, %xmm2 (esc)
  \taddsd\t%xmm2, %xmm0 (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  integral_f32:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tmodff@PLT (esc)
  \tmovss\t(%rsp), %xmm0 (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
