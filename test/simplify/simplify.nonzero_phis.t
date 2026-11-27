Look for nonzero values and powers of two through PHIs that feed each other.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.nonzero_phis.ll
  func @carried {
    ^entry(%0:state, %n:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      %2:llvm<i32> = g.iconst [1]
      %3:llvm<i1> = g.iconst [1]
      g.br
      > ^loop %0, %1
    ^loop(%4:state, %i:llvm<i32>):
      %next:llvm<i32> = g.add %i, %2
      %done:llvm<i1> = g.icmp [pred=$g.eq] %next, %n
      g.br [probabilities=(0x04000000, 0x7c000000)] %done
      > ^exit %4
      > ^loop %4, %next
    ^exit(%5:state):
      g.return
      > ^abi_exit %5, %3
    ^abi_exit(%6:state, %7:llvm<i1>):
  }
  func @carried_power {
    ^entry(%0:state, %n:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      %2:llvm<i32> = g.iconst [1]
      %3:llvm<i32> = g.iconst [1]
      %4:state = g.arbitrary_state
      g.br
      > ^loop %0, %1
    ^loop(%5:state, %i:llvm<i32>):
      %next:llvm<i32> = g.add %i, %2
      %done:llvm<i1> = g.icmp [pred=$g.eq] %next, %n
      g.br [probabilities=(0x04000000, 0x7c000000)] %done
      > ^exit %5
      > ^loop %5, %next
    ^exit(%6:state):
      g.return
      > ^abi_exit %6, %3
    ^abi_exit(%7:state, %8:llvm<i32>):
  }
  func @zero_start {
    ^entry(%0:state, %n:llvm<i32>):
      %1:llvm<i32> = g.iconst [0]
      %2:llvm<i32> = g.iconst [3]
      %3:llvm<i32> = g.iconst [1]
      g.br
      > ^loop %0, %1, %2, %1
    ^loop(%4:state, %a:llvm<i32>, %b:llvm<i32>, %i:llvm<i32>):
      %next:llvm<i32> = g.add %i, %3
      %done:llvm<i1> = g.icmp [pred=$g.eq] %next, %n
      g.br [probabilities=(0x04000000, 0x7c000000)] %done
      > ^exit %4
      > ^loop %4, %b, %a, %next
    ^exit(%5:state):
      %o:llvm<i32> = g.or %b, %a
      %r:llvm<i1> = g.icmp [pred=$g.ne] %o, %1
      g.return
      > ^abi_exit %5, %r
    ^abi_exit(%6:state, %7:llvm<i1>):
  }
