target triple = "x86_64-unknown-linux-gnu"

define i64 @count_one(i64 %x, i64 %count) {
  %remainder = urem i64 %x, 3
  %divides = icmp eq i64 %remainder, 0
  %increment = zext i1 %divides to i64
  %result = add i64 %count, %increment
  ret i64 %result
}

define i64 @subtract_one(i64 %x, i64 %count) {
  %remainder = urem i64 %x, 3
  %divides = icmp eq i64 %remainder, 0
  %decrement = zext i1 %divides to i64
  %result = sub i64 %count, %decrement
  ret i64 %result
}

define i64 @subtract_below_unsigned_max(i64 %x, i64 %count) {
  %test = icmp ule i64 %x, -2
  %decrement = zext i1 %test to i64
  %result = sub i64 %count, %decrement
  ret i64 %result
}
