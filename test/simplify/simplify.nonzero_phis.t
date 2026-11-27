Look for nonzero values through PHIs that feed each other.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.nonzero_phis.ll
  func @carried {
    ^entry(%0:state, %n:llvm<i32>):
      %1:llvm<i32> = g.iconst [1]
      %2:llvm<i32> = g.iconst [2]
      %3:llvm<i32> = g.iconst [0]
      g.br
      > ^loop %0, %1, %2, %3
    ^loop(%4:state, %a:llvm<i32>, %b:llvm<i32>, %i:llvm<i32>):
      %next:llvm<i32> = g.add %i, %1
      %done:llvm<i1> = g.icmp [pred=$g.eq] %next, %n
      g.br [probabilities=(0x04000000, 0x7c000000)] %done
      > ^exit %4
      > ^loop %4, %b, %a, %next
    ^exit(%5:state):
      %r:llvm<i1> = g.icmp [pred=$g.ne] %a, %3
      g.return
      > ^abi_exit %5, %r
    ^abi_exit(%6:state, %7:llvm<i1>):
  }
