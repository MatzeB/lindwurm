define void @s32(ptr %p, i32 %v) {
  store i32 %v, ptr %p, align 4
  ret void
}

define void @s64(ptr %p, i64 %v) {
  store i64 %v, ptr %p, align 8
  ret void
}

define void @si32(ptr %p) {
  store i32 42, ptr %p, align 4
  ret void
}
