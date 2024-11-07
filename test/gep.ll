define ptr @foo(ptr %p, i32 %a, i32 %b) {
  %res = getelementptr [33 x i32], ptr %p, i32 %a, i32 %b
  ret ptr %res
}
