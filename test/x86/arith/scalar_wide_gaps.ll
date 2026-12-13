target triple = "x86_64-unknown-linux-gnu"

define i256 @multiply(i256 %a, i256 %b) {
  %product = mul i256 %a, %b
  ret i256 %product
}

define void @multiply_into(ptr %out, ptr %a, ptr %b) {
  %left = load i256, ptr %a, align 1
  %right = load i256, ptr %b, align 1
  %product = call i256 @multiply(i256 %left, i256 %right)
  store i256 %product, ptr %out, align 1
  ret void
}

define i32 @dispatch(i64 %high, i64 %low) {
  %hi = zext i64 %high to i128
  %top = shl i128 %hi, 64
  %lo = zext i64 %low to i128
  %value = or i128 %top, %lo
  switch i128 %value, label %miss [
    i128 1, label %positive
    i128 18446744073709551616, label %upper
    i128 -170141183460469231731687303715884105728, label %negative
    i128 -170141183460469231731687303715884105727, label %negative
    i128 -18446744073709551616, label %other
    i128 18446744073709551619, label %other
  ], !prof !0
positive:
  ret i32 1
upper:
  ret i32 2
negative:
  ret i32 3
other:
  ret i32 4
miss:
  ret i32 0
}

!0 = !{!"branch_weights", i32 34, i32 5, i32 6, i32 8, i32 3, i32 2, i32 5}
