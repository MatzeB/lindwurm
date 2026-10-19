define i64 @nested(i64 noundef %n, i64 noundef %m) {
entry:
 br label %outer
outer:
 %i = phi i64 [0, %entry], [%inext, %latch]
 %sum = phi i64 [0, %entry], [%total, %latch]
 %square = mul i64 %i, %i
 %start = add i64 %sum, %square
 br label %inner
inner:
 %j = phi i64 [0, %outer], [%jnext, %inner]
 %s = phi i64 [%start, %outer], [%total, %inner]
 %pos = add i64 %i, %j
 %total = add i64 %s, %pos
 %jnext = add nuw nsw i64 %j, 1
 %again = icmp ult i64 %jnext, %m
 br i1 %again, label %inner, label %latch
latch:
 %inext = add nuw nsw i64 %i, 1
 %outeragain = icmp ult i64 %inext, %n
 br i1 %outeragain, label %outer, label %exit
exit:
 ret i64 %total
}

define i64 @nested_three(i64 noundef %n, i64 noundef %m, i64 noundef %k) {
entry:
 br label %parent
parent:
 %p = phi i64 [0, %entry], [%pnext, %parent_latch]
 %pcopy = phi i64 [0, %entry], [%pcopy_next, %parent_latch]
 %psum = phi i64 [0, %entry], [%total, %parent_latch]
 %psquare = mul i64 %p, %pcopy
 %pstart = add i64 %psum, %psquare
 br label %outer
outer:
 %i = phi i64 [0, %parent], [%inext, %latch]
 %icopy = phi i64 [0, %parent], [%icopy_next, %latch]
 %sum = phi i64 [%pstart, %parent], [%total, %latch]
 %square = mul i64 %i, %icopy
 %start = add i64 %sum, %square
 br label %inner
inner:
 %j = phi i64 [0, %outer], [%jnext, %inner]
 %s = phi i64 [%start, %outer], [%total, %inner]
 %pi = add i64 %p, %i
 %pos = add i64 %pi, %j
 %total = add i64 %s, %pos
 %jnext = add nuw nsw i64 %j, 1
 %again = icmp ult i64 %jnext, %k
 br i1 %again, label %inner, label %latch
latch:
 %inext = add nuw nsw i64 %i, 1
 %icopy_next = add i64 %icopy, 1
 %outeragain = icmp ult i64 %inext, %m
 br i1 %outeragain, label %outer, label %parent_latch
parent_latch:
 %pnext = add nuw nsw i64 %p, 1
 %pcopy_next = add i64 %pcopy, 1
 %parentagain = icmp ult i64 %pnext, %n
 br i1 %parentagain, label %parent, label %exit
exit:
 ret i64 %total
}
