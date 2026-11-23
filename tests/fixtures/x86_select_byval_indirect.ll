%struct.D = type { i32, i32, i64, double, ptr }

define i32 @indirect(ptr %fn, ptr %a, ptr %d, ptr %e) {
  %r = call i32 %fn(ptr noundef %a, ptr noundef nonnull byval(%struct.D) align 8 %d, ptr noundef byval(%struct.D) %e, i32 5)
  ret i32 %r
}

define ptr @pass_returned(ptr %fn, ptr %p) {
  %r = call ptr %fn(ptr returned %p, i32 1)
  ret ptr %r
}
