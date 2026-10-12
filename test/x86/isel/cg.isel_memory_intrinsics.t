The common non-volatile memory intrinsics lower through the reusable libc-call
path, with the intrinsic-only volatile argument omitted from the ABI arguments.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o memory_intrinsics.s ${TESTDIR}/isel_memory_intrinsics.ll
  $ rg '^\tcallq\t(memcpy|memmove|memset)@PLT$' memory_intrinsics.s
  \tcallq\tmemcpy@PLT (esc)
  \tcallq\tmemset@PLT (esc)
  \tcallq\tmemmove@PLT (esc)

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o memory_intrinsics memory_intrinsics.s ${TESTDIR}/memory_intrinsics.c && ./memory_intrinsics
  > fi
