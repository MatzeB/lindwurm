A remainder by a unit vanishes before its product is simplified.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.unit_remainder.ll
  func @srem_1 {
    ^entry(%0:state, %x:llvm<i32>, %y:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      %2:state = g.arbitrary_state
      g.return
      > ^exit %0, %1
    ^exit(%3:state, %4:llvm<i32>):
  }
  func @srem_neg1 {
    ^entry(%0:state, %x:llvm<i32>, %y:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i32>):
  }
  func @urem_1 {
    ^entry(%0:state, %x:llvm<i32>, %y:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      %2:state = g.arbitrary_state
      g.return
      > ^exit %0, %1
    ^exit(%3:state, %4:llvm<i32>):
  }
  func @urem_neg1 {
    ^entry(%0:state, %x:llvm<i32>, %y:llvm<i32>):
      %1:state = g.arbitrary_state
      %2:llvm<i32> = g.iconst [-1]
      %r:llvm<i32> = g.urem %x, %2, %1
      %p:llvm<i32> = g.mul %r, %y
      g.return
      > ^exit %0, %p
    ^exit(%3:state, %4:llvm<i32>):
  }
