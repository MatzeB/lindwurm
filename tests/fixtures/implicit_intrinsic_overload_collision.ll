define void @f(i32 %a, i64 %b) {
entry:
  %x = call i32 @llvm.test.overload(i32 %a)
  %y = call i32 @llvm.test.overload(i64 %b)
  ret void
}
