define i32 @alloca(i64 %v) {
  %p = alloca i64, align 8
  store i64 %v, ptr %p, align 8
  %p2 = getelementptr i8, ptr %p, i32 1
  %res = load i32, ptr %p2, align 1
  ret i32 %res
}
