`llvm.fshl` and `llvm.fshr` of bytes and words, as llc selects them
(x86/isel/__init__.py, isel/expand.py): a rotate is `rolb`/`rorb` or
`rolw`/`rorw`; a funnel of two words is `shldw`/`shrdw`, its variable count
masked to 15 first, since those take it modulo 32 and leave the result
undefined past 16. There is no byte `shld`: a funnel of two bytes puts them
side by side in 32 bits and shifts that by the count modulo 8. nbench,
paq8p, consumer-typeset and ALAC use them.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o funnel.s ${TESTDIR}/funnel_shift_narrow.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' funnel.s
  rotl8:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \trolb\t$3, %al (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  rotl8v:
  \t.cfi_startproc (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \trolb\t%cl, %al (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  rotr8v:
  \t.cfi_startproc (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \trorb\t%cl, %al (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  rotl16:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \trolw\t$8, %ax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  rotl16v:
  \t.cfi_startproc (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \trolw\t%cl, %ax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshl16:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshldw\t$5, %si, %ax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshl16v:
  \t.cfi_startproc (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tandl\t$15, %ecx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshldw\t%cl, %si, %ax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshr16v:
  \t.cfi_startproc (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tandl\t$15, %ecx (esc)
  \tmovq\t%rsi, %rax (esc)
  \tshrdw\t%cl, %di, %ax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshl8:
  \t.cfi_startproc (esc)
  \tmovzbl\t%dil, %edi (esc)
  \tshll\t$8, %edi (esc)
  \tmovzbl\t%sil, %esi (esc)
  \torl\t%esi, %edi (esc)
  \tleal\t(,%rdi,8), %eax (esc)
  \tshrl\t$8, %eax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshl8v:
  \t.cfi_startproc (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tshll\t$8, %eax (esc)
  \tmovzbl\t%sil, %esi (esc)
  \torl\t%esi, %eax (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tandl\t$7, %ecx (esc)
  \tshll\t%cl, %eax (esc)
  \tshrl\t$8, %eax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  fshr8v:
  \t.cfi_startproc (esc)
  \tmovzbl\t%dil, %eax (esc)
  \tshll\t$8, %eax (esc)
  \tmovzbl\t%sil, %esi (esc)
  \torl\t%esi, %eax (esc)
  \tmovq\t%rdx, %rcx (esc)
  \tandl\t$7, %ecx (esc)
  \tshrl\t%cl, %eax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
