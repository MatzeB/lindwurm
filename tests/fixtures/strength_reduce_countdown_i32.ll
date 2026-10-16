declare void @g(i32)
define void @f(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %d = sub i32 %n, %i
  call void @g(i32 %d)
  %i.next = add i32 %i, 1
  %stop = icmp eq i32 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
