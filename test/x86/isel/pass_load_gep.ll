define i32 @load_gep(ptr %base, i64 %index) "target-cpu"="core2" {
  %address = getelementptr i32, ptr %base, i64 %index
  %value = load i32, ptr %address, align 4
  ret i32 %value
}
