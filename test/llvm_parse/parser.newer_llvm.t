Syntax of an LLVM newer than the pinned one parses and prints back.

  $ PATH=${TESTDIR}/../..:$PATH

  $ parser_test.py ${TESTDIR}/newer_llvm.ll
  define ptr addrspace(1) @nonnull(ptr %p) {
  0:
    %cast = addrspacecast nonnull ptr %p to ptr addrspace(1)
    ret ptr addrspace(1) %cast
  }
  define <2 x float> @elementwise(ptr %p, <2 x float> %v) {
  0:
    %loaded = load atomic elementwise <2 x float>, ptr %p monotonic, align 4
    %old = atomicrmw elementwise fadd ptr %p, <2 x float> %v seq_cst
    ret <2 x float> %old
  }
