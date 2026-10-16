No x86 instruction loads or stores 3, 5, 6 or 7 bytes. Such an access
becomes power-of-two pieces, little end first, in the state chain
(x86/isel/lower_generic.py), as LLVM legalizes it: a load joins the pieces
with zero extensions, shifts and ors, a store shifts its value down for
each piece. The masks scalar legalization adds are redundant.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o odd.s ${TESTDIR}/odd_width.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' odd.s
  store24:
  \t.cfi_startproc (esc)
  \tmovw\t%si, (%rdi) (esc)
  \tandl\t$16777215, %esi (esc)
  \tshrl\t$16, %esi (esc)
  \tmovb\t%sil, 2(%rdi) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  load24:
  \t.cfi_startproc (esc)
  \tmovzwl\t(%rdi), %eax (esc)
  \tmovzbl\t2(%rdi), %edi (esc)
  \tshll\t$16, %edi (esc)
  \torl\t%edi, %eax (esc)
  \tandl\t$16777215, %eax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  store40:
  \t.cfi_startproc (esc)
  \tmovl\t%esi, (%rdi) (esc)
  \tmovabsq\t$1099511627775, %rax (esc)
  \tandq\t%rax, %rsi (esc)
  \tshrq\t$32, %rsi (esc)
  \tmovb\t%sil, 4(%rdi) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  load56:
  \t.cfi_startproc (esc)
  \tmovl\t(%rdi), %eax (esc)
  \tmovzwl\t4(%rdi), %ecx (esc)
  \tshlq\t$32, %rcx (esc)
  \torq\t%rcx, %rax (esc)
  \tmovzbl\t6(%rdi), %edi (esc)
  \tshlq\t$48, %rdi (esc)
  \torq\t%rdi, %rax (esc)
  \tshlq\t$8, %rax (esc)
  \tsarq\t$8, %rax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
