target triple = "x86_64-unknown-linux-gnu"

@local_values = internal constant [4 x i64] [i64 7, i64 61, i64 45, i64 92]
@external_values = external global [4 x i64]

declare void @record(ptr, i32)

define ptr @local_address() {
  ret ptr getelementptr ([4 x i64], ptr @local_values, i64 0, i64 2)
}

define i64 @local_element(i64 %index) {
  %p = getelementptr [4 x i64], ptr @local_values, i64 0, i64 %index
  %v = load i64, ptr %p, align 8
  ret i64 %v
}

define i64 @external_element(i64 %index) {
  %p = getelementptr [4 x i64], ptr @external_values, i64 0, i64 %index
  %v = load i64, ptr %p, align 8
  ret i64 %v
}

define void @dense_dispatch(i32 %index, ptr %destination) {
  switch i32 %index, label %default [
    i32 0, label %case0
    i32 1, label %case1
    i32 2, label %case2
    i32 3, label %case3
    i32 4, label %case4
    i32 5, label %case5
    i32 6, label %case6
    i32 8, label %case8
    i32 9, label %case9
    i32 10, label %case10
    i32 11, label %case11
  ]
default:
  call void @record(ptr %destination, i32 -1)
  ret void
case0:
  call void @record(ptr %destination, i32 10)
  ret void
case1:
  call void @record(ptr %destination, i32 32)
  ret void
case2:
  call void @record(ptr %destination, i32 64)
  ret void
case3:
  call void @record(ptr %destination, i32 9)
  ret void
case4:
  call void @record(ptr %destination, i32 76)
  ret void
case5:
  call void @record(ptr %destination, i32 54)
  ret void
case6:
  call void @record(ptr %destination, i32 21)
  ret void
case8:
  call void @record(ptr %destination, i32 43)
  ret void
case9:
  call void @record(ptr %destination, i32 18)
  ret void
case10:
  call void @record(ptr %destination, i32 11)
  ret void
case11:
  call void @record(ptr %destination, i32 30)
  ret void
}

define i64 @local_byte_offset(i64 %offset) {
  %p = getelementptr i8, ptr @local_values, i64 %offset
  %value = load i64, ptr %p, align 8
  ret i64 %value
}
