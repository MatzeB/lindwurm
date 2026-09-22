The bits of a register above a narrow value are unspecified, so whatever
reads them extends the value first: a right shift zero- or sign-extends its
operand, `abs` sign-extends it, and `zext` masks odd widths. A comparison is 0
or 1 in the whole register already, so extending it is free. So is anything
else whose register is extended that way already, as `mir/extension.py` knows:
a narrow load, a 32-bit result, a loop variable through its block argument.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o narrow_ops.s ${TESTDIR}/isel_narrow_ops.ll
  $ rg '^(_\w+:|\t(mov[sz]\w+|and[lq]|mov[lq]|lea[lq]|sh[lr][lq]|add[lq]|sar[lq]|neg[lq]|cmov\w+|set\w+)\t)' narrow_ops.s
  _lshr8:
  \tmovzbl\t%dil, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t$1, %eax (esc)
  _ashr16:
  \tmovswl\t%di, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$3, %eax (esc)
  _lshr8_var:
  \tmovzbl\t%dil, %edi (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t%cl, %eax (esc)
  _ashr8_var:
  \tmovsbl\t%dil, %edi (esc)
  \tmovq\t%rsi, %rcx (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t%cl, %eax (esc)
  _ashr12:
  \tshll\t$20, %edi (esc)
  \tsarl\t$20, %edi (esc)
  \tsarl\t$2, %edi (esc)
  \tshll\t$20, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsarl\t$20, %eax (esc)
  _lshr48:
  \tandq\t%rax, %rdi (esc)
  \tshrq\t$5, %rdi (esc)
  \tandq\t%rax, %rdi (esc)
  \tmovq\t%rdi, %rax (esc)
  _abs8:
  \tmovsbl\t%dil, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs16:
  \tmovswl\t%di, %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs32:
  \tmovq\t%rdi, %rax (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs64:
  \tmovq\t%rdi, %rax (esc)
  \tnegq\t%rax (esc)
  \tcmovlq\t%rdi, %rax (esc)
  _zext_compare:
  \tsetl\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  _zext_compare64:
  \tsetb\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  _zext_i1:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$1, %eax (esc)
  _zext_i12:
  \tmovq\t%rdi, %rax (esc)
  \tandl\t$4095, %eax (esc)
  _lshr_load8:
  \tmovzbl\t(%rdi), %edi (esc)
  \tmovq\t%rdi, %rax (esc)
  \tshrl\t$2, %eax (esc)
  _zext_add32:
  \tleal\t(%rdi,%rsi), %eax (esc)
  _zext_loop:
  \tmovl\t$0, %eax (esc)
  \tmovq\t%rax, %rcx (esc)
  \tmovq\t%rdx, %rax (esc)
  \tleal\t1(%rax), %edx (esc)
  \tleaq\t(%rcx,%rax), %rcx (esc)
  \tmovq\t%rcx, %rax (esc)
  _zext_argument:
  \tmovl\t%edi, %eax (esc)

The results agree with the C compiler's.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o narrow_ops narrow_ops.s ${TESTDIR}/narrow_ops.c && ./narrow_ops
  > fi
