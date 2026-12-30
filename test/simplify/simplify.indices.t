Follow aggregate fields by their index paths.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.indices.ll
  func @replace_field {
    ^entry(%0:state, %a:llvm<{ i32, i32 }>):
      g.return
      > ^exit %0, %a
    ^exit(%1:state, %2:llvm<{ i32, i32 }>):
  }
  func @read_back {
    ^entry(%0:state, %a:llvm<{ i32, i32 }>, %x:llvm<i32>, %y:llvm<i32>):
      g.return
      > ^exit %0, %x
    ^exit(%1:state, %2:llvm<i32>):
  }
