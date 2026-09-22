The bits of a register above a narrow value are unspecified, so whatever
reads them extends the value first: a right shift zero- or sign-extends its
operand, `abs` sign-extends it, and `zext` masks odd widths. A comparison is 0
or 1 in the whole register already, so extending it is free.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o narrow_ops.s ${TESTDIR}/isel_narrow_ops.ll
  $ rg '^(_\w+:|\t(mov[sz]\w+|and[lq]|sh[lr][lq]|sar[lq]|neg[lq]|cmov\w+|set\w+)\t)' narrow_ops.s
  _lshr8:
  \tmovzbl\t%dil, %edi (esc)
  \tshrl\t$1, %eax (esc)
  _ashr16:
  \tmovswl\t%di, %edi (esc)
  \tsarl\t$3, %eax (esc)
  _lshr8_var:
  \tmovzbl\t%dil, %edi (esc)
  \tshrl\t%cl, %eax (esc)
  _ashr8_var:
  \tmovsbl\t%dil, %edi (esc)
  \tsarl\t%cl, %eax (esc)
  _ashr12:
  \tshll\t$20, %edi (esc)
  \tsarl\t$20, %edi (esc)
  \tsarl\t$2, %edi (esc)
  \tshll\t$20, %edi (esc)
  \tsarl\t$20, %eax (esc)
  _lshr48:
  \tandq\t%rax, %rdi (esc)
  \tshrq\t$5, %rdi (esc)
  \tandq\t%rax, %rdi (esc)
  _abs8:
  \tmovsbl\t%dil, %edi (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs16:
  \tmovswl\t%di, %edi (esc)
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs32:
  \tnegl\t%eax (esc)
  \tcmovll\t%edi, %eax (esc)
  _abs64:
  \tnegq\t%rax (esc)
  \tcmovlq\t%rdi, %rax (esc)
  _zext_compare:
  \tsetl\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  _zext_compare64:
  \tsetb\t%al (esc)
  \tmovzbl\t%al, %eax (esc)
  _zext_i1:
  \tandl\t$1, %eax (esc)
  _zext_i12:
  \tandl\t$4095, %eax (esc)

The results agree with the C compiler's.

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o narrow_ops narrow_ops.s ${TESTDIR}/narrow_ops.c && ./narrow_ops
  > fi
