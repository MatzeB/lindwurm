  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o conversions.s ${TESTDIR}/vector_conversions.ll
  $ grep -c cvtdq2pd conversions.s
  3
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o conversions conversions.s && ./conversions
  > fi

Unsigned inputs without the nonnegative promise need a different expansion.

  $ sed 's/uitofp nneg/uitofp/' ${TESTDIR}/vector_conversions.ll > unsigned.ll
  $ cg_test.py unsigned.ll 2>&1 | tail -1
  ValueError: X86 vector uitofp currently requires nneg

Feature checking applies to conversions as well as arithmetic.

  $ sed 's/+sse2/-sse2/' ${TESTDIR}/vector_conversions.ll > disabled.ll
  $ cg_test.py disabled.ll 2>&1 | tail -1
  ValueError: @signed_pair: X86 vector selection requires SSE2 (and SSE)
