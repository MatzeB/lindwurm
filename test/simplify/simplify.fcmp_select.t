Thread floating comparisons over selects.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.fcmp_select.ll
  func @swapped {
    ^entry(%0:state, %a:llvm<double>, %b:llvm<double>):
      %c:llvm<i1> = g.fcmp [pred=$g.ogt] %b, %a
      g.return
      > ^exit %0, %c
    ^exit(%1:state, %2:llvm<i1>):
  }
  func @kept {
    ^entry(%0:state, %a:llvm<double>, %b:llvm<double>):
      %c:llvm<i1> = g.fcmp [pred=$g.olt] %a, %b
      %s:llvm<double> = g.select %c, %a, %b
      %r:llvm<i1> = g.fcmp [pred=$g.oge] %s, %b
      g.return
      > ^exit %0, %r
    ^exit(%1:state, %2:llvm<i1>):
  }
