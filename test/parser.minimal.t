  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/minimal.ll
  define i64 @foobar() {
    ret i64 42
  }

