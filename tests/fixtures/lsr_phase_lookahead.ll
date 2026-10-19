; Reduced simulator argument lookahead: both address phases share a selected
; counter, while the promised original increment remains live in a comparison.
declare void @consume(i64)
define i64 @walk(ptr %table, i64 %count) {
entry:
  %enter = icmp sgt i64 %count, 1
  br i1 %enter, label %loop, label %small
loop:
  %i = phi i64 [1, %entry], [%next, %check]
  %p = getelementptr i64, ptr %table, i64 %i
  %value = load i64, ptr %p, align 8
  call void @consume(i64 %value)
  %next = add nuw nsw i64 %i, 1
  %more = icmp samesign ult i64 %next, %count
  br i1 %more, label %check, label %exhausted
check:
  %q = getelementptr i64, ptr %table, i64 %next
  %lookahead = load i64, ptr %q, align 8
  %again = icmp ne i64 %lookahead, 0
  br i1 %again, label %loop, label %stop
stop:
  ret i64 %next
exhausted:
  ret i64 %next
small:
  ret i64 1
}
