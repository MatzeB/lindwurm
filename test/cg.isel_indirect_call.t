Indirect calls lower their computed target through `CALL64r`. This covers both
ordinary function pointers and the pair of loads used for a C++ virtual call.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o indirect_call.s ${TESTDIR}/isel_indirect_call.ll
  $ rg '^\tcallq\t\*%' indirect_call.s
  \tcallq\t*%rax (esc)
  \tcallq\t*%rax (esc)

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o indirect_call indirect_call.s ${TESTDIR}/indirect_call.c && ./indirect_call
  > fi
