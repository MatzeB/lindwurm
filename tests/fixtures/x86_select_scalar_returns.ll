define i32 @c() {
  ret i32 42
}
define i32 @id(i32 %a) {
  ret i32 %a
}
define void @v() {
  ret void
}
define i64 @big() {
  ret i64 -1
}
define i64 @big2() {
  ret i64 81985529216486895
}
define i32 @u() {
  ret i32 undef
}
define ptr @p(ptr %a, i64 %b) {
  ret ptr %a
}
