`llvm.scmp` and `llvm.ucmp` expand to `zext(a > b) - zext(a < b)` in the
result type (isel/expand.py), as LLVM's expandCMP() does: one comparison,
two `setcc` and a subtraction. The unsigned form becomes `seta; sbb $0`,
the borrow of the comparison standing in for `a < b`. SPASS, gs, SIBsim4,
pifft and JM's coder and decoder sort with them.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o cmp.s ${TESTDIR}/three_way_compare.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)' cmp.s
  scmp32:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetg\t%al (esc)
  \tsetl\t%cl (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  \t.cfi_endproc (esc)
  ucmp32:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, %edi (esc)
  \tseta\t%al (esc)
  \tsbbl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  \t.cfi_endproc (esc)
  scmp64:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsetg\t%al (esc)
  \tsetl\t%cl (esc)
  \tsubl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  \t.cfi_endproc (esc)
  ucmp8:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpb\t$10, %dil (esc)
  \tseta\t%al (esc)
  \tsbbl\t$0, %eax (esc)
  \tretq (esc)
  .Lfunc_end3:
  \t.cfi_endproc (esc)
  scmp_branch:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetg\t%al (esc)
  \tsetl\t%cl (esc)
  \tsubl\t%ecx, %eax (esc)
  \tsets\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  \t.cfi_endproc (esc)
