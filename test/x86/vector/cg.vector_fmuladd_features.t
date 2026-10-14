Keep: llvm.fma requires one rounding and its unsupported lowering is rejected.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ PYTHON_COLORS=0 cg_test.py -o /dev/null ${TESTDIR}/vector_fma_rejected.ll 2>&1 | tail -1
  Exception: X86 ISel does not handle builtin llvm.fma.f64
