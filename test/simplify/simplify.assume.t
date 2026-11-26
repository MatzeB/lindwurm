Simplify a comparison an llvm.assume implies.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.assume.ll
  func @dominated {
    ^entry(%0:state, %x:llvm<i8>, %y:llvm<i8>):
      %1:llvm<i1> = g.iconst [1]
      %c:llvm<i1> = g.icmp [pred=$g.ult] %x, %y
      g.builtin_call [callee_name="llvm.assume", function_type=llvm<"void (i1)">] %c
      g.br
      > ^next %0
    ^next(%2:state):
      g.return
      > ^exit %2, %1
    ^exit(%3:state, %4:llvm<i1>):
  }
