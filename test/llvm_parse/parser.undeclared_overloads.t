  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/undeclared_overloads.ll
  define i64 @suffixed(i32 %a, i64 %b) {
  0:
    %small = call i32 @llvm.umax.i32(i32 %a, i32 1)
    %large = call i64 @llvm.umax.i64(i64 %b, i64 2)
    ret i64 %large
  }
  declare i32 @llvm.umax.i32(i32, i32)
  declare i64 @llvm.umax.i64(i64, i64)
