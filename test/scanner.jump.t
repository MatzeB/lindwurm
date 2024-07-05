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
  %block2
  label %block2
  ret
  void
  }
  end of stream
