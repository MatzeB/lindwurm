target triple = "x86_64-unknown-linux-gnu"
define i64 @join(i64 %x, i64 %y) {
 %a = and i64 %x, 7
 %b = shl i64 %y, 3
 %r = or i64 %a, %b
 ret i64 %r
}
define i64 @address(i64 %x, i64 %y, ptr %p) {
 %a = and i64 %x, 7
 %b = shl i64 %y, 3
 %r = or i64 %a, %b
 %q = getelementptr i8, ptr %p, i64 %r
 %v = load i64, ptr %q, align 1
 ret i64 %v
}

define i32 @join32(i32 %x, i32 %y) {
  %a = and i32 %x, 3
  %b = shl i32 %y, 2
  %r = or i32 %a, %b
  ret i32 %r
}
define i64 @overlap(i64 %x, i64 %y) {
  %a = and i64 %x, 15
  %b = shl i64 %y, 3
  %r = or i64 %a, %b
  ret i64 %r
}
define i64 @unknown(i64 %x, i64 %y) {
  %r = or i64 %x, %y
  ret i64 %r
}
define i64 @shared_shift(i64 %x, i64 %y) {
  %a = and i64 %x, 7
  %b = shl i64 %y, 3
  %r = or i64 %a, %b
  %out = xor i64 %r, %y
  ret i64 %out
}
define i1 @zero_test(i64 %x, i64 %y) {
  %a = and i64 %x, 7
  %b = shl i64 %y, 3
  %r = or i64 %a, %b
  %zero = icmp eq i64 %r, 0
  ret i1 %zero
}
define i64 @tagged(i64 %x) {
  %a = and i64 %x, -8
  %r = or i64 %a, 3
  ret i64 %r
}

define <2 x i32> @vector_fields(<2 x i32> %x, <2 x i32> %y) {
  %a = and <2 x i32> %x, <i32 3, i32 3>
  %b = shl <2 x i32> %y, <i32 2, i32 2>
  %r = or <2 x i32> %a, %b
  ret <2 x i32> %r
}
define <2 x i32> @vector_overlap_lane(<2 x i32> %x, <2 x i32> %y) {
  %a = and <2 x i32> %x, <i32 3, i32 7>
  %b = shl <2 x i32> %y, <i32 2, i32 2>
  %r = or <2 x i32> %a, %b
  ret <2 x i32> %r
}
