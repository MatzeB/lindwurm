  $ PYTHONPATH=${TESTDIR}/../.. python -m llvm_parse.scanner < ${TESTDIR}/jump.ll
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
