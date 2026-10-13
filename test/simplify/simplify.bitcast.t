Simplify the bitcasts of generic MIR.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.bitcast.ll
  func @constant {
    ^entry(%0:state):
      %1:llvm<i32> = g.constant [constant="i32 1065353216"]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i32>):
  }
  func @vector_constant {
    ^entry(%0:state):
      %1:llvm<i32> = g.constant [constant="i32 131073"]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i32>):
  }
  func @identity {
    ^entry(%0:state, %x:llvm<i32>):
      g.return
      > ^exit %0, %x
    ^exit(%1:state, %2:llvm<i32>):
  }
  func @pair {
    ^entry(%0:state, %x:llvm<i64>):
      g.return
      > ^exit %0, %x
    ^exit(%1:state, %2:llvm<i64>):
  }
  func @kept {
    ^entry(%0:state, %x:llvm<i32>):
      %r:llvm<float> = g.bitcast %x
      g.return
      > ^exit %0, %r
    ^exit(%1:state, %2:llvm<float>):
  }
