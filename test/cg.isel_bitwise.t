  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o bitwise.s ${TESTDIR}/isel_bitwise.ll
  $ rg '^\t(and|or|xor)[lq]\t' bitwise.s
  \tandl\t%esi, %eax (esc)
  \tandl\t$305419896, %eax (esc)
  \tandl\t(%rsi), %eax (esc)
  \tandq\t%rsi, %rax (esc)
  \tandq\t$-1, %rax (esc)
  \tandq\t(%rsi), %rax (esc)
  \torl\t%esi, %eax (esc)
  \torl\t$305419896, %eax (esc)
  \torl\t(%rsi), %eax (esc)
  \torq\t%rsi, %rax (esc)
  \torq\t$-1, %rax (esc)
  \torq\t(%rsi), %rax (esc)
  \txorl\t%esi, %eax (esc)
  \txorl\t$305419896, %eax (esc)
  \txorl\t(%rsi), %eax (esc)
  \txorq\t%rsi, %rax (esc)
  \txorq\t$-1, %rax (esc)
  \txorq\t(%rsi), %rax (esc)

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o bitwise bitwise.s ${TESTDIR}/bitwise.c && ./bitwise
  > fi
