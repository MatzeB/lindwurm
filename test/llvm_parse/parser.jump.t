  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/jump.ll | sed -Ee 's/id=[0-9]+/id=XXX/g'
  define void @foobar() {
  entry:
    br label %block2
  
  block2:
    ret void
  }

