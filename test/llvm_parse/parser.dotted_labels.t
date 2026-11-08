  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/dotted_labels.ll
  declare i32 @printf(ptr, ...)
  define i32 @dotted(i1 %c) {
  entry:
    br i1 %c, label %..loopexit8_crit_edge.i, label %...three
  
  ..loopexit8_crit_edge.i:
    br label %...three
  
  ...three:
    %r = phi i32 [1, %..loopexit8_crit_edge.i], [2, %entry]
    ret i32 %r
  }
