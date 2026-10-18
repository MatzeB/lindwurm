define i1 @compare(i8 %start) {
entry:
  br label %loop
loop:
  %iv = phi i8 [ %start, %entry ], [ %next, %loop ]
  %test = icmp eq i8 %iv, 42
  %next = add i8 %iv, 1
  br i1 false, label %loop, label %exit
exit:
  ret i1 %test
}
define i1 @pointer_compare(ptr %base, i8 %n) {
entry:
  %bound = getelementptr i8, ptr %base, i64 64
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]
  %test = icmp eq ptr %p, %bound
  %next = getelementptr i8, ptr %p, i64 1
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i1 %test
}
define i64 @phi_edges(i64 %start, i64 %step, i8 %n, i1 %choose) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %latch ]
  %index = phi i8 [ 0, %entry ], [ %index_next, %latch ]
  %next = add i64 %iv, %step
  br i1 %choose, label %left, label %right
left:
  %scaled = mul i64 %iv, 4
  br label %latch
right:
  %shifted = add i64 %iv, 7
  br label %latch
latch:
  %joined = phi i64 [ %scaled, %left ], [ %shifted, %right ]
  %index_next = add i8 %index, 1
  %again = icmp ult i8 %index_next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %joined
}
