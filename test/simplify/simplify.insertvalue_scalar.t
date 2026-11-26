Keep the insertion of a scalar constant.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.insertvalue_scalar.ll
  func @constant_field {
    ^entry(%0:state, %a:llvm<{ i32, i32 }>):
      %1:llvm<i32> = g.iconst [5]
      %r:llvm<{ i32, i32 }> = g.insert_value [indices=(0)] %a, %1
      g.return
      > ^exit %0, %r
    ^exit(%2:state, %3:llvm<{ i32, i32 }>):
  }
