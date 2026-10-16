declare void @g(i16)
define void @f(i16 %n) {
entry:
  br label %loop
loop:
  %i = phi i16 [ 0, %entry ], [ %i.next, %loop ]
  %d = sub i16 %n, %i
  call void @g(i16 %d)
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}
