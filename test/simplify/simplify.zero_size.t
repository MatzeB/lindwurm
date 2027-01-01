A load inside an array of empty structs, whose stride is zero, is poison
past the end; nothing divides by a size of zero.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.zero_size.ll
  func @load_in_empty {
    ^entry(%0:state):
      %1:llvm<i32> = g.poison
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i32>):
  }
  func @difference_of_empty {
    ^entry(%0:state, %base:llvm<ptr>, %target:llvm<ptr>):
      %1:llvm<ptr> = g.poison
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<ptr>):
  }
