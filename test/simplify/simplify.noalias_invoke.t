Simplify a compare of an invoked noalias function's result with an alloca.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.noalias_invoke.ll
  func @invoked_new {
    personality ptr @__gxx_personality_v0
    ^entry(%0:state, %n:llvm<i64>):
      %_Znam:llvm<ptr> = g.global [@_Znam]
      %1:llvm<{ ptr, i32 }> = g.arbitrary
      %use:llvm<ptr> = g.global [@use]
      %2:llvm<i32> = g.iconst [1]
      %local:llvm<ptr> = g.alloca [align=4, allocated_type=llvm<i32>] %2
      %3:llvm<i1> = g.iconst [0]
      %array:llvm<ptr>, %4:state = g.invoke [function_type=llvm<"ptr (i64)">, probabilities=(0x7ffff800, 0x00000800)] %_Znam, %n, %0
      > ^cont %4
      > ^pad.pad %4, %1
    ^cont(%5:state):
      %6:state = g.call [function_type=llvm<"void (ptr, ptr)">] %use, %local, %array, %5
      g.return
      > ^exit %6, %3
    ^pad.pad(%7:state, %8:llvm<{ ptr, i32 }>) landing_pad(cleanup):
      g.br
      > ^pad %7
    ^pad(%9:state):
      g.resume %8, %9
    ^exit(%10:state, %11:llvm<i1>):
  }
