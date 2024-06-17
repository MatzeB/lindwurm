  $ PATH=${TESTDIR}/..:$PATH

  $ scanner_test.py < ${TESTDIR}/euclid.ll
  define
  i32
  @gcd
  (
  i32
  %arg0
  ,
  i32
  %arg1
  )
  {
  label %entry
  br
  label
  %loop
  label %loop
  %a
  =
  phi
  i32
  [
  %arg0
  ,
  %entry
  ]
  ,
  [
  %b
  ,
  %body
  ]
  %b
  =
  phi
  i32
  [
  %arg1
  ,
  %entry
  ]
  ,
  [
  %mod
  ,
  %body
  ]
  %cond
  =
  icmp
  eq
  i32
  %b
  ,
  0
  br
  i1
  %cond
  ,
  label
  %exit
  ,
  label
  %body
  label %body
  %mod
  =
  srem
  i32
  %a
  ,
  %b
  br
  label
  %loop
  label %exit
  ret
  i32
  %a
  }
  end of stream
