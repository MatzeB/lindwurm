  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/jump.ll | sed -Ee 's/id=[0-9]+/id=XXX/g'
  define void @foobar() {
  entry:
    br label %exit
  
  exit:
    ret void
  }

