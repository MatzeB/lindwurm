define i32 @srem_1(i32 %x, i32 %y) {
  %r = srem i32 %x, 1
  %p = mul i32 %r, %y
  ret i32 %p
}

define i32 @srem_neg1(i32 %x, i32 %y) {
  %r = srem i32 %x, -1
  %p = mul i32 %r, %y
  ret i32 %p
}

define i32 @urem_1(i32 %x, i32 %y) {
  %r = urem i32 %x, 1
  %p = mul i32 %r, %y
  ret i32 %p
}

define i32 @urem_neg1(i32 %x, i32 %y) {
  %r = urem i32 %x, -1
  %p = mul i32 %r, %y
  ret i32 %p
}
