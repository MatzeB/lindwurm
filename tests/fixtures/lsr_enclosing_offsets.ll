; Enclosing row offsets used by four adjacent non-affine products.
define i64 @nested(i1 %enter, i8 %outer.trips, i8 %inner.trips) {
entry:
  br i1 %enter, label %outer, label %exit
outer:
  %i = phi i64 [0, %entry], [%i.next, %latch]
  %outer.sum = phi i64 [0, %entry], [%sum.next, %latch]
  %i.next = add nuw nsw i64 %i, 1
  %i2 = add nuw nsw i64 %i, 2
  %i3 = add nuw nsw i64 %i, 3
  %i4 = add nuw nsw i64 %i, 4
  br label %inner
inner:
  %j = phi i64 [0, %outer], [%j.next, %inner]
  %sum = phi i64 [%outer.sum, %outer], [%sum.next, %inner]
  %index = add nuw nsw i64 %i, %j
  %x1 = add nuw nsw i64 %i.next, %j
  %x2 = add nuw nsw i64 %i2, %j
  %x3 = add nuw nsw i64 %i3, %j
  %x4 = add nuw nsw i64 %i4, %j
  %p0 = mul i64 %index, %x1
  %p1 = mul i64 %x1, %x2
  %p2 = mul i64 %x2, %x3
  %p3 = mul i64 %x3, %x4
  %s0 = add i64 %p0, %p1
  %s1 = add i64 %p2, %p3
  %s2 = add i64 %s0, %s1
  %sum.next = add i64 %sum, %s2
  %j.next = add nuw nsw i64 %j, 1
  %inner.limit = zext i8 %inner.trips to i64
  %inner.again = icmp ult i64 %j.next, %inner.limit
  br i1 %inner.again, label %inner, label %latch
latch:
  %outer.limit = zext i8 %outer.trips to i64
  %outer.again = icmp ult i64 %i.next, %outer.limit
  br i1 %outer.again, label %outer, label %exit
exit:
  %result = phi i64 [7, %entry], [%sum.next, %latch]
  ret i64 %result
}
