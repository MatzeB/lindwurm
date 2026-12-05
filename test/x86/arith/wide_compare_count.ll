target triple = "x86_64-unknown-linux-gnu"

define i64 @count_ult(i128 %a, i128 %b, i64 %count) {
  %cmp = icmp ult i128 %a, %b
  %increment = zext i1 %cmp to i64
  %sum = add i64 %count, %increment
  ret i64 %sum
}

define i64 @count_ule(i128 %a, i128 %b, i64 %count) {
  %cmp = icmp ule i128 %a, %b
  %increment = zext i1 %cmp to i64
  %sum = add i64 %count, %increment
  ret i64 %sum
}

define i64 @count_ugt(i128 %a, i128 %b, i64 %count) {
  %cmp = icmp ugt i128 %a, %b
  %increment = zext i1 %cmp to i64
  %sum = add i64 %count, %increment
  ret i64 %sum
}

define i64 @count_uge(i128 %a, i128 %b, i64 %count) {
  %cmp = icmp uge i128 %a, %b
  %increment = zext i1 %cmp to i64
  %sum = add i64 %increment, %count
  ret i64 %sum
}

define i64 @count_shared(i128 %a, i128 %b, i64 %count, ptr %seen) {
  %cmp = icmp ule i128 %a, %b
  %increment = zext i1 %cmp to i64
  store i64 %increment, ptr %seen
  %sum = add i64 %count, %increment
  ret i64 %sum
}
