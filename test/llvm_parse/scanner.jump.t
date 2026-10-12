  $ PATH=${TESTDIR}/../..:$PATH

  $ scanner_test.py < ${TESTDIR}/jump.ll
  define
  void
  @foobar
  (
  )
  {
  entry:
  br
  label
  %block2
  block2:
  ret
  void
  }
  end of stream
