target triple = "x86_64-unknown-linux-gnu"

declare i4 @llvm.cttz.i4(i4, i1 immarg)
declare i13 @llvm.ctlz.i13(i13, i1 immarg)
declare i97 @llvm.cttz.i97(i97, i1 immarg)
declare i97 @llvm.ctlz.i97(i97, i1 immarg)

define i32 @trailing4(i32 %input) {
  %narrow = trunc i32 %input to i4
  %count = call i4 @llvm.cttz.i4(i4 %narrow, i1 false)
  %result = zext i4 %count to i32
  ret i32 %result
}

define i32 @leading13(i32 %input) {
  %narrow = trunc i32 %input to i13
  %count = call i13 @llvm.ctlz.i13(i13 %narrow, i1 true)
  %result = zext i13 %count to i32
  ret i32 %result
}

define i32 @trailing97(i128 %input) {
  %narrow = trunc i128 %input to i97
  %count = call i97 @llvm.cttz.i97(i97 %narrow, i1 false)
  %result = trunc i97 %count to i32
  ret i32 %result
}

define i32 @leading97(i128 %input) {
  %narrow = trunc i128 %input to i97
  %count = call i97 @llvm.ctlz.i97(i97 %narrow, i1 false)
  %result = trunc i97 %count to i32
  ret i32 %result
}
