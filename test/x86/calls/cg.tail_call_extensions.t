A call marked `tail` still extends its signext and zeroext arguments to 32
bits; only `musttail` would need lowering of its own (x86/isel/abi_phases.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o pass.s ${TESTDIR}/tail_call_extensions.ll
  $ sed -n '/^pass:/,/^\.Lfunc_end/p' pass.s
  pass:
  \tmovsbl\t(%rdi), %edi (esc)
  \tmovzbl\t%sil, %esi (esc)
  \tjmp\tshow@PLT (esc)
  .Lfunc_end0:
