  $ PATH=${TESTDIR}/..:$PATH

  $ scanner_test.py < ${TESTDIR}/minimal.ll
  define
  i64
  @foobar
  (
  )
  {
  ret
  i64
  42
  }
  end of stream
