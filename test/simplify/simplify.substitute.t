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
  func @keep_guard {
    ^entry(%0:state, %x:llvm<i8>):
      %1:llvm<i8> = g.iconst [-2]
      %eq:llvm<i1> = g.icmp [pred=$g.eq] %x, %1
      %2:llvm<i8> = g.iconst [2]
      %3:llvm<i8> = g.iconst [4]
      %sum:llvm<i8> = g.add [flags=("nuw", "nsw")] %x, %3
      %r:llvm<i8> = g.select %eq, %2, %sum
      g.return
      > ^exit %0, %r
    ^exit(%4:state, %5:llvm<i8>):
  }
  func @refine {
    ^entry(%0:state, %x:llvm<i8>):
      %1:llvm<i8> = g.iconst [2]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<i8>):
  }
