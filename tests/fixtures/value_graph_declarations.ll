declare void @sink(i32)
declare i32 @format(ptr, ...)
define i32 @identity(i32 %value) {
entry:
  ret i32 %value
}
