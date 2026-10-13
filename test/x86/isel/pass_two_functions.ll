; Two functions in one capture: each gets its own output block.
define i32 @shl_add(i32 %x, i32 %y) {
  %shifted = shl i32 %x, 2
  %sum = add i32 %shifted, %y
  ret i32 %sum
}

define i64 @below(i32 %a, i32 %b) {
  %lt = icmp ult i32 %a, %b
  %wide = zext i1 %lt to i64
  ret i64 %wide
}
