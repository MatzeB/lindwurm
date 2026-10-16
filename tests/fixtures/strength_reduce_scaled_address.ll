define void @f(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = getelementptr i32, ptr %p, i64 %i
  store i32 0, ptr %a
  %i.next = add nuw nsw i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
