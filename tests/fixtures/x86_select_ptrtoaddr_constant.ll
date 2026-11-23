@g = global i64 0
@h = global [4 x i32] zeroinitializer

define i64 @address_of_global() {
  %v = add i64 ptrtoaddr (ptr @g to i64), 8
  ret i64 %v
}

define void @store_address(ptr %p) {
  store i64 ptrtoaddr (ptr getelementptr inbounds ([4 x i32], ptr @h, i64 0, i64 2) to i64), ptr %p, align 8
  ret void
}
