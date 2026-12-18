Keep a PHI of an invoke's result and undef where the result does not exist
on every path.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.invoke_undef_phi.ll
  func @joined_at_normal_destination {
    personality ptr @__gxx_personality_v0
    ^entry(%0:state):
      %callee:llvm<ptr> = g.global [@callee]
      %1:llvm<{ ptr, i32 }> = g.arbitrary
      %2:llvm<i64> = g.undef
      %r:llvm<i64>, %3:state = g.invoke [function_type=llvm<"i64 ()">, probabilities=(0x7ffff800, 0x00000800)] %callee, %0
      > ^join %3, %r
      > ^pad.pad %3, %1
    ^pad.pad(%4:state, %5:llvm<{ ptr, i32 }>) landing_pad(cleanup):
      g.br
      > ^pad %4
    ^pad(%6:state):
      %x:llvm<ptr> = g.extract_value [indices=(0)] %5
      %v:llvm<ptr>, %7:state = g.load [align=8, volatile=true] %x, %6
      g.br
      > ^join %7, %2
    ^join(%8:state, %p:llvm<i64>):
      g.return
      > ^exit %8, %p
    ^exit(%9:state, %10:llvm<i64>):
  }
  func @normal_edge_dominates {
    personality ptr @__gxx_personality_v0
    ^entry(%0:state, %c:llvm<i1>):
      %callee:llvm<ptr> = g.global [@callee]
      %1:llvm<{ ptr, i32 }> = g.arbitrary
      %r:llvm<i64>, %2:state = g.invoke [function_type=llvm<"i64 ()">, probabilities=(0x7ffff800, 0x00000800)] %callee, %0
      > ^cont %2
      > ^pad.pad %2, %1
    ^cont(%3:state):
      g.br [probabilities=(0x40000000, 0x40000000)] %c
      > ^join %3
      > ^other %3
    ^other(%4:state):
      g.br
      > ^join %4
    ^pad.pad(%5:state, %6:llvm<{ ptr, i32 }>) landing_pad(cleanup):
      g.br
      > ^pad %5
    ^pad(%7:state):
      g.resume %6, %7
    ^join(%8:state):
      g.return
      > ^exit %8, %r
    ^exit(%9:state, %10:llvm<i64>):
  }
