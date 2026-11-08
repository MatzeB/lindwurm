  $ PYTHONPATH=${TESTDIR}/../.. python -m llvm_parse.scanner < ${TESTDIR}/simple.ll
  define
  i32
  @add_two
  (
  i32
  %a0
  ,
  i32
  %a1
  )
  {
  %res
  =
  add
  i32
  %a0
  ,
  %a1
  ret
  i32
  %res
  }
  end of stream
