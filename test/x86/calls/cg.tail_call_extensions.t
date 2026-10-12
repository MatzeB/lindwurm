A call marked `tail` still extends its signext and zeroext arguments to 32
bits; only `musttail` would need lowering of its own (x86/isel/abi_phases.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o pass.s ${TESTDIR}/tail_call_extensions.ll
  $ grep -P '^\tmov[sz]b' pass.s
  \tmovsbl\t(%rdi), %edi (esc)
  \tmovzbl\t%sil, %esi (esc)
  $ cg_test.py -o check.s ${TESTDIR}/tail_call_extensions_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o pass pass.s check.s && ./pass
  > fi
  -128 255
