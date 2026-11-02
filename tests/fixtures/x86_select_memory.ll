@g = global i32 0
@ext = external global i32
define void @st(ptr %p, i32 %v) {
  store i32 %v, ptr %p
  ret void
}
define void @st8(ptr %p) {
  store i8 7, ptr %p
  ret void
}
define i32 @ld(ptr %p) {
  %v = load i32, ptr %p
  ret i32 %v
}
define i64 @ld64(ptr %p) {
  %v = load i64, ptr %p
  ret i64 %v
}
define i8 @ld8(ptr %p) {
  %v = load i8, ptr %p
  ret i8 %v
}
define void @stg(i32 %v) {
  store i32 %v, ptr @g
  ret void
}
define void @stext(i32 %v) {
  store i32 %v, ptr @ext
  ret void
}
define void @loc() {
  %a = alloca i32
  store i32 5, ptr %a
  ret void
}
define ptr @gep(ptr %p, i64 %i) {
  %q = getelementptr i32, ptr %p, i64 %i
  ret ptr %q
}
define double @ldd(ptr %p) {
  %v = load double, ptr %p
  ret double %v
}
define void @std(ptr %p, double %x) {
  store double %x, ptr %p
  ret void
}
