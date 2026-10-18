declare i16 @llvm.umax.i16(i16, i16)
declare i8 @llvm.umax.i8(i8, i8)
define i8 @f(i16 %a, i16 %b, i1 %choose) {
entry:
  br label %loop
loop:
  %wide = call i16 @llvm.umax.i16(i16 %a, i16 %b)
  %narrow = trunc i16 %wide to i8
  %outer = call i8 @llvm.umax.i8(i8 %narrow, i8 7)
  br i1 %choose, label %loop, label %exit
exit:
  ret i8 %outer
}
