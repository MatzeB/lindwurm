@g = global i32 0 #0 "global"
declare ptr @allocate(i64, ...) allocsize(0)
define range(i32 0, 8) i32 @f(ptr captures(none) initializes((0, 4)) %p, i64 %n) nounwind #0 {
entry:
  %r = call ptr (i64, ...) @allocate(i64 %n, ptr %p) nofree #0
  ret i32 1
}
attributes #0 = { "shared"="value" }
