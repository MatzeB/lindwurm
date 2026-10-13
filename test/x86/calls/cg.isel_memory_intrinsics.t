The libc calls receive destination, source/fill and length in RDI, RSI,
and RDX. Memset zero-extends its byte argument to int; the intrinsic volatile
flag is absent. Keep memmove for overlapping regions and restore the frame.

The common non-volatile memory intrinsics lower through the reusable libc-call
path, with the intrinsic-only volatile argument omitted from the ABI arguments.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o memory_intrinsics.s ${TESTDIR}/isel_memory_intrinsics.ll
  $ sed -n '/^_.*:/,/^\.Lfunc_end/p' memory_intrinsics.s
  _memcpy:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tmemcpy@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  _memset:
  \tsubq\t$8, %rsp (esc)
  \tmovzbl\t%sil, %esi (esc)
  \tcallq\tmemset@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  _memmove:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tmemmove@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
