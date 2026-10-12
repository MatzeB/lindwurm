define i32 @abs(i32 %x) {
  %neg = sub i32 0, %x
  %lt = icmp slt i32 %x, 0
  %result = select i1 %lt, i32 %neg, i32 %x
  ret i32 %result
}
