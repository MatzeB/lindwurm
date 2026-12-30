Use the comparison predicate under equality substitution.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.substitute.ll
  func @impossible {
    ^entry(%0:state, %x:llvm<i32>):
      %1:llvm<i1> = g.iconst [0]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i1>):
  }
  func @implied {
    ^entry(%0:state, %x:llvm<i32>):
      %1:llvm<i32> = g.iconst [3]
      %eq:llvm<i1> = g.icmp [pred=$g.eq] %x, %1
      g.return
      > ^exit %0, %eq
    ^exit(%2:state, %3:llvm<i1>):
  }
