  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/minimal.ll
  define i64 @foobar() {
  v0:
    ret i64 42
  }

