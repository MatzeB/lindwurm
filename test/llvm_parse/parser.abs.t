  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/../inputs/abs.ll
  define i32 @_my_abs(i32 %v) {
  0:
    %neg = sub i32 0, %v
    %lt0 = icmp slt i32 %v, 0
    %sel = select i1 %lt0, i32 %neg, i32 %v
    ret i32 %sel
  }

