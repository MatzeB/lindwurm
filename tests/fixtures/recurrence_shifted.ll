define i32 @scalar(i32 %start, i32 %stride, i1 %again) {
entry:
  %future = add i32 %start, %stride
  br label %loop
loop:
  %late = phi i32 [ %start, %entry ], [ %current, %loop ]
  %current = phi i32 [ %future, %entry ], [ %next, %loop ]
  %next = add i32 %current, %stride
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %late
}

define i64 @chain(i8 %start, i8 %stride, i1 %again) {
entry:
  %first = add nuw nsw i8 %start, %stride
  %second = add nuw nsw i8 %first, %stride
  br label %loop
loop:
  %late2 = phi i8 [ %start, %entry ], [ %late1, %loop ]
  %late1 = phi i8 [ %first, %entry ], [ %current, %loop ]
  %current = phi i8 [ %second, %entry ], [ %next, %loop ]
  %wide = zext i8 %late2 to i64
  %signed = sext i8 %late2 to i64
  %next = add nuw nsw i8 %current, %stride
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %wide
}

define ptr @pointer(ptr %base, i64 %stride, i1 %again) {
entry:
  %future = getelementptr i8, ptr %base, i64 %stride
  br label %loop
loop:
  %late = phi ptr [ %base, %entry ], [ %current, %loop ]
  %current = phi ptr [ %future, %entry ], [ %next, %loop ]
  %address = getelementptr i8, ptr %late, i64 3
  %integer = ptrtoint ptr %late to i64
  %next = getelementptr i8, ptr %current, i64 %stride
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %address
}

define i32 @mismatch(i32 %start, i32 %stride, i1 %again) {
entry:
  %future = add i32 %start, %stride
  %wrong = add i32 %future, 1
  br label %loop
loop:
  %late = phi i32 [ %start, %entry ], [ %current, %loop ]
  %current = phi i32 [ %wrong, %entry ], [ %next, %loop ]
  %next = add i32 %current, %stride
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %late
}

define i32 @multiple_backedges(i1 %choose) {
entry:
  br label %loop
loop:
  %late = phi i32 [ 0, %entry ], [ %current, %left ], [ %current, %right ]
  %current = phi i32 [ 1, %entry ], [ %next, %left ], [ %next, %right ]
  %next = add i32 %current, 1
  br i1 %choose, label %left, label %right
left:
  br label %loop
right:
  br i1 %choose, label %loop, label %exit
exit:
  ret i32 %late
}

define i32 @zero_stride(i1 %again) {
entry:
  br label %loop
loop:
  %late = phi i32 [ 1, %entry ], [ %current, %loop ]
  %current = phi i32 [ 1, %entry ], [ %next, %loop ]
  %next = add i32 %current, 0
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %late
}

define i32 @mutual(i1 %again) {
entry:
  br label %loop
loop:
  %a = phi i32 [ 0, %entry ], [ %b, %loop ]
  %b = phi i32 [ 1, %entry ], [ %a, %loop ]
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %a
}

define i64 @bounded() {
entry:
  br label %loop
loop:
  %late = phi i8 [ 0, %entry ], [ %current, %loop ]
  %current = phi i8 [ 1, %entry ], [ %next, %loop ]
  %wide = zext i8 %late to i64
  %signed = sext i8 %late to i64
  %next = add i8 %current, 1
  %go = icmp ult i8 %current, 10
  br i1 %go, label %loop, label %exit
exit:
  %escaped = phi i8 [ %late, %loop ]
  %result = zext i8 %escaped to i64
  ret i64 %result
}
