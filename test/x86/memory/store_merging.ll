; Stores of constants to adjacent addresses, one right after the other in
; memory order, become one store of both constants' bytes (isel/
; store_merging.py). The last five functions keep their stores apart.

@g = global [16 x i32] zeroinitializer

define void @pair(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 4
  store i32 7, ptr %p
  store i32 8, ptr %b
  ret void
}

define void @pair_reversed() {
  store i32 8, ptr getelementptr (i8, ptr @g, i64 36)
  store i32 7, ptr getelementptr (i8, ptr @g, i64 32)
  ret void
}

define void @four_halves(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 2
  %c = getelementptr i8, ptr %p, i64 4
  %d = getelementptr i8, ptr %p, i64 6
  store i16 1, ptr %p
  store i16 2, ptr %b
  store i16 3, ptr %c
  store i16 4, ptr %d
  ret void
}

define void @bytes_all_ones(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 1
  store i8 -1, ptr %p
  store i8 -1, ptr %b
  ret void
}

define i32 @load_between(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 4
  store i32 7, ptr %p
  %v = load i32, ptr %p
  store i32 8, ptr %b
  ret i32 %v
}

define void @different_bases(ptr %p, ptr %q) {
  %b = getelementptr i8, ptr %q, i64 4
  store i32 7, ptr %p
  store i32 8, ptr %b
  ret void
}

define void @gap(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 8
  store i32 7, ptr %p
  store i32 8, ptr %b
  ret void
}

define void @volatile_second(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 4
  store i32 7, ptr %p
  store volatile i32 8, ptr %b
  ret void
}

define void @different_sizes(ptr %p) {
  %b = getelementptr i8, ptr %p, i64 4
  store i32 7, ptr %p
  store i16 8, ptr %b
  ret void
}
