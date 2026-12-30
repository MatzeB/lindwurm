target triple = "aarch64-unknown-linux-gnu"

declare void @format(ptr, ptr, ptr, ...)

define void @integer_call(ptr %a, ptr %b, ptr %fmt) {
  call void (ptr, ptr, ptr, ...) @format(ptr %a, ptr %b, ptr %fmt,
      i32 8, i32 -7, i32 6, i32 -5, i32 4, i32 -3, i32 2, i32 -1)
  ret void
}
