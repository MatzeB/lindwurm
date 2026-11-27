Thread floating comparisons with the select or PHI on the right.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.fcmp_swapped.ll
  func @select_right {
    ^entry(%0:state, %c:llvm<i1>, %a:llvm<double>, %b:llvm<double>):
      %s:llvm<double> = g.select %c, %a, %b
      %r:llvm<i1> = g.fcmp [pred=$g.olt] %a, %s
      g.return
      > ^exit %0, %r
    ^exit(%1:state, %2:llvm<i1>):
  }
  func @phi_right {
    ^entry(%0:state, %c:llvm<i1>, %a:llvm<double>):
      %1:llvm<double> = g.fconst [0x1p+0]
      %2:llvm<double> = g.fconst [0x1p+1]
      g.br [probabilities=(0x40000000, 0x40000000)] %c
      > ^one %0
      > ^two %0
    ^one(%3:state):
      g.br
      > ^join %3, %1
    ^two(%4:state):
      g.br
      > ^join %4, %2
    ^join(%5:state, %p:llvm<double>):
      %r:llvm<i1> = g.fcmp [pred=$g.olt] %a, %p
      g.return
      > ^exit %5, %r
    ^exit(%6:state, %7:llvm<i1>):
  }
