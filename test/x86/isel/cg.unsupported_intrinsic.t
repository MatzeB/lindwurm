An intrinsic the x86 backend does not compile is refused by the name of its
function, not an internal error.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py ${TESTDIR}/unsupported_intrinsic_reject.ll -o out.s
  error: @scaled_product: unsupported x86 intrinsic llvm.smul.fix.i32
  [1]
