Indirect calls lower a computed target through `CALL64r`, or fold a single-use
target load into `CALL64m`. The latter covers the vtable loads of a C++ virtual
call, including an indexed virtual-method slot.

  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o indirect_call.s ${TESTDIR}/isel_indirect_call.ll
  $ rg '^\tcallq\t(\*%|\*\(|\*8\()' indirect_call.s
  \tcallq\t*%rax (esc)
  \tcallq\t*(%rax) (esc)
  \tcallq\t*8(%rax) (esc)

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o indirect_call indirect_call.s ${TESTDIR}/indirect_call.c && ./indirect_call
  > fi
