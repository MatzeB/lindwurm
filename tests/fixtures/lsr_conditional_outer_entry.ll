; The outer entry may skip the loop. Only the inner loop is prepared by LSR.
define i64 @nested(i1 %enter, i8 %outer.trips, i8 %inner.trips) {
entry:
  br i1 %enter, label %outer, label %exit
outer:
  %i = phi i64 [0, %entry], [%i.next, %latch]
  %outer.sum = phi i64 [0, %entry], [%sum.next, %latch]
  %row = mul i64 %i, 19
  br label %inner
inner:
  %j = phi i64 [0, %outer], [%j.next, %inner]
  %sum = phi i64 [%outer.sum, %outer], [%sum.next, %inner]
  %index = add i64 %row, %j
  %sum.next = add i64 %sum, %index
  %j.next = add nuw nsw i64 %j, 1
  %inner.limit = zext i8 %inner.trips to i64
  %inner.again = icmp ult i64 %j.next, %inner.limit
  br i1 %inner.again, label %inner, label %latch
latch:
  %i.next = add nuw nsw i64 %i, 1
  %outer.limit = zext i8 %outer.trips to i64
  %outer.again = icmp ult i64 %i.next, %outer.limit
  br i1 %outer.again, label %outer, label %exit
exit:
  %result = phi i64 [7, %entry], [%sum.next, %latch]
  ret i64 %result
}
