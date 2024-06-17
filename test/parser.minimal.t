  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/minimal.ll
  define i32 @foobar() {
    ret i32 0
  }

