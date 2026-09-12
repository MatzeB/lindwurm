define i32 @lea32_left(i32 %a, i32 %b) {
  %s = add i32 %a, 7
  %r = add i32 %s, %b
  ret i32 %r
}

define i32 @lea32_right(i32 %a, i32 %b) {
  %s = add i32 7, %b
  %r = add i32 %a, %s
  ret i32 %r
}

define i32 @lea32_outer(i32 %a, i32 %b) {
  %s = add i32 %a, %b
  %r = add i32 7, %s
  ret i32 %r
}

define i32 @lea32_scaled(i32 %a, i32 %b) {
  %s = shl i32 %a, 2
  %r = add i32 %s, %b
  ret i32 %r
}

define i32 @lea32_scaled_offset(i32 %a, i32 %b) {
  %s = add i32 %b, 3
  %t = shl i32 %s, 2
  %r = add i32 %a, %t
  ret i32 %r
}

define i32 @lea32_negative(i32 %a, i32 %b) {
  %s = sub i32 %a, 7
  %r = add i32 %s, %b
  ret i32 %r
}

define i64 @lea64_left(i64 %a, i64 %b) {
  %s = add i64 %a, 7
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @lea64_right(i64 %a, i64 %b) {
  %s = add i64 7, %b
  %r = add i64 %a, %s
  ret i64 %r
}

define i64 @lea64_outer(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %r = add i64 7, %s
  ret i64 %r
}

define i64 @lea64_scaled(i64 %a, i64 %b) {
  %s = shl i64 %a, 2
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @lea64_scaled_offset(i64 %a, i64 %b) {
  %s = add i64 %b, 3
  %t = shl i64 %s, 2
  %r = add i64 %a, %t
  ret i64 %r
}

define i64 @lea64_negative(i64 %a, i64 %b) {
  %s = sub i64 %a, 7
  %r = add i64 %s, %b
  ret i64 %r
}

define i32 @load_left(i64 %a, i64 %b) {
  %s = add i64 %a, 7
  %r = add i64 %s, %b
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define i32 @load_right(i64 %a, i64 %b) {
  %s = add i64 7, %b
  %r = add i64 %a, %s
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define i32 @load_outer(i64 %a, i64 %b) {
  %s = add i64 %a, %b
  %r = add i64 7, %s
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define i32 @load_scaled(i64 %a, i64 %b) {
  %s = shl i64 %a, 2
  %r = add i64 %s, %b
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define i32 @load_scaled_offset(i64 %a, i64 %b) {
  %s = add i64 %b, 3
  %t = shl i64 %s, 2
  %r = add i64 %a, %t
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define i32 @load_negative(i64 %a, i64 %b) {
  %s = sub i64 %a, 7
  %r = add i64 %s, %b
  %p = inttoptr i64 %r to ptr
  %v = load i32, ptr %p
  ret i32 %v
}

define void @store_scaled_offset(ptr %a, i64 %b, i32 %v) {
  %s = add i64 %b, 3
  %t = shl i64 %s, 2
  %p = getelementptr i8, ptr %a, i64 %t
  store i32 %v, ptr %p
  ret void
}

define ptr @gep_negative(ptr %p) {
  %r = getelementptr i32, ptr %p, i32 4294967295
  ret ptr %r
}

define ptr @gep_large(ptr %p) {
  %r = getelementptr i8, ptr %p, i64 2147483648
  ret ptr %r
}

define i64 @lea_min(i64 %a, i64 %b) {
  %s = add i64 %a, -2147483648
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @lea_max(i64 %a, i64 %b) {
  %s = add i64 %a, 2147483647
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @lea_too_large(i64 %a, i64 %b) {
  %s = add i64 %a, 2147483648
  %r = add i64 %s, %b
  ret i64 %r
}

define i64 @three_terms(i64 %a, i64 %b, i64 %c) {
  %s = add i64 %a, %b
  %r = add i64 %s, %c
  ret i64 %r
}

define i64 @two_scales(i64 %a, i64 %b) {
  %s = shl i64 %a, 2
  %t = shl i64 %b, 3
  %r = add i64 %s, %t
  ret i64 %r
}

define i32 @nested_gep(ptr %p, i64 %a, i64 %b) {
  %s = getelementptr i8, ptr %p, i64 %a
  %t = getelementptr i32, ptr %s, i64 %b
  %r = load i32, ptr %t
  ret i32 %r
}

define i64 @shared_add(i64 %a, i64 %b) {
  %s = add i64 %a, 7
  %t = add i64 %s, %b
  %r = sub i64 %t, %s
  ret i64 %r
}

define i64 @shared_gep_index(ptr %p, i64 %a) {
  %s = add i64 %a, 7
  %q = getelementptr i8, ptr %p, i64 %s
  %v = load i64, ptr %q
  %r = sub i64 %v, %s
  ret i64 %r
}

define i64 @shared_flags(i64 %a, i64 %b) {
  %s = sub i64 %a, 7
  %r = add i64 %s, %b
  %c = icmp eq i64 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i64 %r
no:
  ret i64 %b
}

define i32 @narrow_address(ptr %p, i32 %a) {
  %s = add i32 %a, 7
  %t = zext i32 %s to i64
  %q = getelementptr i8, ptr %p, i64 %t
  %r = load i32, ptr %q
  ret i32 %r
}

define i64 @narrow_pointer(i64 %a) {
  %s = trunc i64 %a to i32
  %p = inttoptr i32 %s to ptr
  %r = ptrtoint ptr %p to i64
  ret i64 %r
}
