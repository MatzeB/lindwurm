Use parameter class exclusions in zero arithmetic.

  $ PATH=${TESTDIR}/../..:$PATH

  $ simplify_test.py ${TESTDIR}/simplify.nofpclass.ll
  func @add {
    ^entry(%0:state, %x:llvm<double>):
      g.return
      > ^exit %0, %x
    ^exit(%1:state, %2:llvm<double>):
  }
  func @subtract {
    ^entry(%0:state, %x:llvm<double>):
      g.return
      > ^exit %0, %x
    ^exit(%1:state, %2:llvm<double>):
  }
  func @multiply {
    ^entry(%0:state, %x:llvm<double>):
      %1:llvm<double> = g.fconst [0x0p+0]
      g.return
      > ^exit %0, %1
    ^exit(%2:state, %3:llvm<double>):
  }
  func @keep {
    ^entry(%0:state, %x:llvm<double>):
      %1:llvm<double> = g.fconst [0x0p+0]
      %r:llvm<double> = g.fadd %x, %1
      g.return
      > ^exit %0, %r
    ^exit(%2:state, %3:llvm<double>):
  }
