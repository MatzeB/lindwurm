  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o funnel_shift.s ${TESTDIR}/isel_funnel_shift.ll
  $ rg '^\t(shld|shrd|rol|ror)[lq]\t' funnel_shift.s
  \tshldl\t%cl, %esi, %eax (esc)
  \tshldq\t$7, %rsi, %rax (esc)
  \tshrdl\t%cl, %edi, %eax (esc)
  \tshrdq\t$7, %rdi, %rax (esc)
  \troll\t%cl, %eax (esc)
  \trolq\t$7, %rax (esc)
  \trorl\t%cl, %eax (esc)
  \trorq\t$7, %rax (esc)
  \troll\t%cl, %eax (esc)
  \tshldl\t$7, %esi, %eax (esc)

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o funnel_shift funnel_shift.s ${TESTDIR}/funnel_shift.c && ./funnel_shift
  > fi
