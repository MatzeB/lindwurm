declare i32 @format(ptr, ...)
define i32 @caller(ptr %fmt, ptr %callback, i32 %value) {
entry:
  %direct = call i32 @later(i32 %value)
  %indirect = call i32 %callback(i32 %direct)
  %formatted = call i32 @format(ptr %fmt, i32 %indirect)
  ret i32 %formatted
}
declare i32 @later(i32)
