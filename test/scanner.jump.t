  $ PATH=${TESTDIR}/..:$PATH

  $ scanner_test.py < ${TESTDIR}/jump.ll
  define
  void
  @foobar
  (
  )
  {
  label %entry
  br
  label
  %exit
  label %exit
  ret
  void
  }
  end of stream
