define i32 @merge(i32 %start, i32 %stride, i1 %choose) {
entry:
  br label %loop
loop:
  %iv = phi i32 [ %start, %entry ], [ %left.next, %left ], [ %right.next, %right ]
  br i1 %choose, label %left, label %right
left:
  %left.next = add i32 %iv, %stride
  br label %loop
right:
  %right.next = add i32 %stride, %iv
  br i1 %choose, label %loop, label %exit
exit:
  %escaped = phi i32 [ %right.next, %right ]
  ret i32 %escaped
}

define i64 @pointer(ptr %base, i64 %stride, i1 %choose) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  %next = getelementptr i8, ptr %p, i64 %stride
  %before = ptrtoint ptr %p to i64
  %after = ptrtoint ptr %next to i64
  %distance = sub i64 %after, %before
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %distance
}
