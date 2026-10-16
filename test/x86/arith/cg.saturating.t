Saturating addition and subtraction wrap and then select the bound where
they overflowed (isel/expand.py, as LLVM's expandAddSubSat()): the unsigned
forms compare the result with an operand, the signed ones test the signs of
the operands and the result, the bound being the first operand's sign
smeared and flipped. A population count of an odd width counts the
zero-extended value at the next byte width. gsm and lame use them; the
vector forms go lane by lane.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o saturating.s ${TESTDIR}/saturating.ll
  $ sed -n '/^sadd16:/,/^\.Lfunc_end5/p' saturating.s | grep -vE '^\s*\.(text|globl|p2align|type|size)'
  sadd16:
  \t.cfi_startproc (esc)
  \tmovswl\t%di, %eax (esc)
  \tsarl\t$15, %eax (esc)
  \txorl\t$32767, %eax (esc)
  \tmovq\t%rdi, %rcx (esc)
  \taddl\t%esi, %ecx (esc)
  \txorl\t%ecx, %edi (esc)
  \txorl\t%ecx, %esi (esc)
  \ttestw\t%si, %di (esc)
  \tcmovnsl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  \t.cfi_endproc (esc)
  ssub16:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \txorl\t%edi, %esi (esc)
  \tmovswl\t%di, %ecx (esc)
  \tsarl\t$15, %ecx (esc)
  \txorl\t$32767, %ecx (esc)
  \txorl\t%eax, %edi (esc)
  \ttestw\t%si, %di (esc)
  \tcmovsl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  \t.cfi_endproc (esc)
  uadd32:
  \t.cfi_startproc (esc)
  \tleal\t(%rdi,%rsi), %eax (esc)
  \tcmpl\t%edi, %eax (esc)
  \tmovq\t$-1, %rcx (esc)
  \tcmovbl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  \t.cfi_endproc (esc)
  sadd64:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarq\t$63, %rax (esc)
  \tmovabsq\t$9223372036854775807, %rcx (esc)
  \txorq\t%rcx, %rax (esc)
  \tleaq\t(%rdi,%rsi), %rcx (esc)
  \txorq\t%rcx, %rdi (esc)
  \txorq\t%rcx, %rsi (esc)
  \ttestq\t%rsi, %rdi (esc)
  \tcmovnsq\t%rcx, %rax (esc)
  \tretq (esc)
  .Lfunc_end3:
  \t.cfi_endproc (esc)
  usub8:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpb\t%sil, %dil (esc)
  \tcmovbl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end4:
  \t.cfi_endproc (esc)
  ctpop4:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$15, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$85, %ecx (esc)
  \tshrl\t$1, %eax (esc)
  \tandl\t$85, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$51, %ecx (esc)
  \tmovzbl\t%al, %eax (esc)
  \tshrl\t$2, %eax (esc)
  \tandl\t$51, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tandl\t$15, %ecx (esc)
  \tmovzbl\t%al, %eax (esc)
  \tshrl\t$4, %eax (esc)
  \tandl\t$15, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end5:
