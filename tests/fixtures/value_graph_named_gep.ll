%pair = type { i32, [4 x i64] }
define ptr @field(ptr %base, i64 %index) {
entry:
  %slot = getelementptr %pair, ptr %base, i64 %index, i32 1, i64 2
  ret ptr %slot
}
